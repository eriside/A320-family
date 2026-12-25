# A3XX ground operations (custom, FlyByWire EFB "Ground" / "Payload" style)
#  - load plan (passengers, cargo/bags, block fuel) from the SimBrief OFP or set by hand
#  - boarding / deboarding with passengers and bags loaded over time (instant / fast / real)
#  - refuelling: real = existing fuel truck + refuel system, fast / instant = tanks set directly
#  - jetway: dock / undock the nearest FlightGear jetway to door L1, else stairs L1 + L4
#  - doors, stairs, baggage loader and catering trucks driven by the boarding
#  - actual ZFW / ZFWCG / block into MCDU INIT B (like the final loadsheet)
# Window: menu A320 > Bodenabfertigung (Boarding/Fuel/Jetway)

var KG2LB = 2.2046226;
var LB2KG = 0.4535924;

# payload stations (A320-main.xml <payload>): 0 fwd cabin, 1 center cabin, 2 aft cabin, 3 fwd cargo, 4 aft cargo, 5 bulk
var CABIN_SHARE = [0.30, 0.38, 0.32];
var CARGO_SHARE = [0.42, 0.46, 0.12];
var CARGO_MAX_KG = [7500 * LB2KG, 10000 * LB2KG, 3300 * LB2KG];
var MAX_PAX = 186;

var opt = props.globals.getNode("/systems/acconfig/options/groundops", 1);
var optSimbriefInstant = opt.initNode("simbrief-instant", 1, "BOOL"); # SimBrief import loads fuel + payload at once
var optSpeed = opt.initNode("speed", "real", "STRING");                # boarding / refuel speed: real, fast, instant

var statusNode = props.globals.initNode("/services/groundops/status", "", "STRING");

var saveOptions = func {
	call(func { acconfig.writeSettings(); }, [], nil, {}, var err = []);
}

var useKg = func { return getprop("/systems/acconfig/options/weight-kgs") ? 1 : 0; }
var wtUnit = func { return useKg() ? "kg" : "lb"; }
var fmtW = func(kg) { return sprintf("%d", math.round(useKg() ? kg : kg * KG2LB)); }

var msg = func(text) {
	statusNode.setValue(text);
	screen.log.write("Bodenabfertigung: " ~ text, 0.4, 0.8, 1);
}

var stationNode = func(n) { return props.globals.getNode("/payload/weight[" ~ n ~ "]/weight-lb", 1); };

var fuelTotalKg = func {
	return (getprop("/consumables/fuel/total-fuel-lbs") or 0) * LB2KG;
}

var tankCapLbs = func(n) {
	var cap = getprop("/consumables/fuel/tank[" ~ n ~ "]/capacity-gal_us") or 0;
	var den = getprop("/consumables/fuel/tank[" ~ n ~ "]/density-ppg") or 6.7;
	return cap * den;
}

# Airbus refuel order: outer wing tanks, inner wing tanks, then center
var setFuelKg = func(kg) {
	var lbs = math.max(kg, 0) * KG2LB;
	var order = [[0, 4], [1, 3], [2]];
	var levels = [0, 0, 0, 0, 0];
	foreach (var grp; order) {
		var capSum = 0;
		foreach (var t; grp) capSum += tankCapLbs(t);
		var put = math.min(lbs, capSum);
		foreach (var t; grp) levels[t] = (capSum > 0) ? put * tankCapLbs(t) / capSum : 0;
		lbs -= put;
	}
	forindex (var t; levels) setprop("/consumables/fuel/tank[" ~ t ~ "]/level-lbs", levels[t]);
}

var maxFuelKg = func {
	var s = 0;
	for (var t = 0; t < 5; t += 1) s += tankCapLbs(t);
	return s * LB2KG;
}

var GroundOps = {
	paxTarget: 0,
	paxKg: 84,          # per passenger incl. hand luggage (SimBrief value when loaded)
	cargoTargetKg: 0,   # bags + freight
	fuelTargetKg: 0,
	pax: 0,             # boarded (float while boarding)
	cargoKg: 0,         # loaded
	mode: "idle",       # idle, boarding, deboarding
	fuelling: 0,        # 0 no, 1 own ramp, 2 fuel truck
	ofpLoaded: 0,
	ofpInfo: "",
	_timer: nil,
	init: func {
		# take over what is in the payload stations now
		var cabin = 0;
		for (var n = 0; n < 3; n += 1) cabin += (stationNode(n).getValue() or 0) * LB2KG;
		var cargo = 0;
		for (var n = 3; n < 6; n += 1) cargo += (stationNode(n).getValue() or 0) * LB2KG;
		me.pax = math.round(cabin / me.paxKg);
		me.cargoKg = cargo;
		me.paxTarget = me.pax;
		me.cargoTargetKg = math.round(cargo);
		me.fuelTargetKg = math.round(fuelTotalKg() / 10) * 10;
		if (me._timer == nil) me._timer = maketimer(0.5, me, me._step);
	},
	# write passengers + cargo into the payload stations
	applyPayload: func {
		var cabinLbs = me.pax * me.paxKg * KG2LB;
		for (var n = 0; n < 3; n += 1) stationNode(n).setDoubleValue(cabinLbs * CABIN_SHARE[n]);
		var rest = me.cargoKg;
		var put = [0, 0, 0];
		for (var k = 0; k < 3; k += 1) {
			put[k] = math.min(me.cargoKg * CARGO_SHARE[k], CARGO_MAX_KG[k]);
			rest -= put[k];
		}
		for (var k = 0; k < 3 and rest > 0.01; k += 1) { # overflow into holds with room left
			var add = math.min(rest, CARGO_MAX_KG[k] - put[k]);
			put[k] += add;
			rest -= add;
		}
		for (var k = 0; k < 3; k += 1) stationNode(3 + k).setDoubleValue(put[k] * KG2LB);
	},
	speed: func { return optSpeed.getValue() or "real"; },
	# ---- SimBrief ----
	fromOfp: func(ofp) {
		var g = func(p) {
			var n = ofp.getNode(p);
			return (n == nil) ? nil : n.getValue();
		};
		var kgs = (g("params/units") != "lbs");
		var f = kgs ? 1 : LB2KG;
		var pax = num(g("weights/pax_count_actual") or g("weights/pax_count") or 0) or 0;
		var paxW = num(g("weights/pax_weight") or 0) or 0;
		var cargo = num(g("weights/cargo") or 0) or 0;
		var fuel = num(g("fuel/plan_ramp") or 0) or 0;
		if (pax <= 0 and cargo <= 0 and fuel <= 0) return 0;
		me.paxTarget = math.clamp(int(pax), 0, MAX_PAX);
		if (paxW > 0) me.paxKg = paxW * f;
		me.cargoTargetKg = math.round(cargo * f);
		me.fuelTargetKg = math.round(fuel * f);
		me.ofpLoaded = 1;
		me.ofpInfo = (g("general/icao_airline") or "") ~ (g("general/flight_number") or "") ~ " " ~ (g("origin/icao_code") or "") ~ "-" ~ (g("destination/icao_code") or "");
		return 1;
	},
	loadOfpFile: func {
		var path = getprop("/sim/fg-home") ~ "/Export/A320-family-simbrief.xml";
		if (!io.exists(path)) { msg("Kein SimBrief-Plan geladen (Aircraft > Simbrief)"); return 0; }
		var data = io.readxml(path);
		if (data == nil or data.getChild("OFP") == nil) { msg("SimBrief-Datei ungueltig"); return 0; }
		if (!me.fromOfp(data.getChild("OFP"))) { msg("SimBrief-Plan ohne Gewichte"); return 0; }
		msg("SimBrief-Werte uebernommen: " ~ me.paxTarget ~ " PAX, Fracht " ~ fmtW(me.cargoTargetKg) ~ ", Fuel " ~ fmtW(me.fuelTargetKg) ~ " " ~ wtUnit());
		return 1;
	},
	# called by the SimBrief parser after an OFP was loaded
	onSimbrief: func(ofp) {
		if (!me.fromOfp(ofp)) return;
		if (optSimbriefInstant.getBoolValue() and onGroundStopped()) {
			me.instantAll();
		} else {
			msg("SimBrief-Werte bereit: " ~ me.paxTarget ~ " PAX, Fuel " ~ fmtW(me.fuelTargetKg) ~ " " ~ wtUnit() ~ " (Boarding/Betanken starten)");
		}
		GroundDialog.redraw();
	},
	# ---- actions ----
	instantAll: func {
		me.stopAll();
		me.pax = me.paxTarget;
		me.cargoKg = me.cargoTargetKg;
		me.applyPayload();
		setFuelKg(me.fuelTargetKg);
		settimer(func { GroundOps.toMcdu(1); }, 1.5); # let JSBSim update weight and CG
		msg("Beladen und betankt: " ~ me.pax ~ " PAX, Fracht " ~ fmtW(me.cargoKg) ~ ", Fuel " ~ fmtW(me.fuelTargetKg) ~ " " ~ wtUnit());
	},
	startBoarding: func {
		if (!onGroundStopped()) { msg("Nur am Boden im Stand"); return; }
		if (me.speed() == "instant") {
			me.pax = me.paxTarget;
			me.cargoKg = me.cargoTargetKg;
			me.applyPayload();
			settimer(func { GroundOps.toMcdu(1); }, 1.5);
			msg("Boarding sofort abgeschlossen");
			return;
		}
		me.mode = "boarding";
		Ground.servicesFor("boarding");
		me._timer.start();
		msg("Boarding gestartet (" ~ (Jetway.docked() ? "Jetway" : "Treppen L1 + L4") ~ ")");
	},
	startDeboarding: func {
		if (!onGroundStopped()) { msg("Nur am Boden im Stand"); return; }
		me.paxTarget = 0;
		me.cargoTargetKg = 0;
		if (me.speed() == "instant") {
			me.pax = 0;
			me.cargoKg = 0;
			me.applyPayload();
			msg("Deboarding sofort abgeschlossen");
			return;
		}
		me.mode = "deboarding";
		Ground.servicesFor("boarding");
		me._timer.start();
		msg("Deboarding gestartet");
	},
	pause: func {
		me.mode = "idle";
		msg("Boarding angehalten");
	},
	startFuel: func {
		if (!onGroundStopped()) { msg("Nur am Boden im Stand"); return; }
		var fob = fuelTotalKg();
		var target = math.min(me.fuelTargetKg, maxFuelKg());
		if (target < fob - 5 or me.speed() == "instant") { # defuel (no truck function for it) or instant
			setFuelKg(target);
			msg((target < fob - 5 ? "Enttankt auf " : "Betankt auf ") ~ fmtW(target) ~ " " ~ wtUnit());
			return;
		}
		if (target - fob < 5) { msg("Treibstoff schon an Bord"); return; }
		if (me.speed() == "real") {
			# real refuel: fuel truck + refuel system of the aircraft (about 900 kg/min)
			setprop("/services/fuel-truck/enable", 1);
			setprop("/services/fuel-truck/connect", 1);
			setprop("/services/fuel-truck/request-lbs", (target - fob) * KG2LB);
			call(func { systems.fuelSvc.newRequest(); systems.fuelSvc.refuel(); }, [], nil, {}, var err = []);
			if (size(err)) {
				me.fuelling = 1; # fall back to own ramp
				print("GroundOps: fuel truck error " ~ err[0]);
			} else {
				me.fuelling = 2;
			}
		} else {
			me.fuelling = 1;
		}
		me._timer.start();
		msg("Betankung laeuft (Ziel " ~ fmtW(target) ~ " " ~ wtUnit() ~ ")");
	},
	stopAll: func {
		me.mode = "idle";
		if (me.fuelling == 2) call(func { systems.fuelSvc.stop(); }, [], nil, {}, var err = []);
		me.fuelling = 0;
	},
	_step: func {
		var dt = 0.5;
		var busy = 0;
		if (me.mode != "idle") {
			if (!onGroundStopped()) { me.mode = "idle"; msg("Boarding abgebrochen (Flugzeug rollt)"); }
		}
		if (me.mode == "boarding" or me.mode == "deboarding") {
			var fast = (me.speed() == "fast");
			var paxRate = fast ? 3.0 : (Jetway.docked() ? 0.25 : 0.4); # pax/s: jetway 15/min, two stairs 24/min
			var cargoRate = fast ? 120 : 9;                               # kg/s, belt loader
			if (me.mode == "deboarding") paxRate *= 1.4;
			var dp = me.paxTarget - me.pax;
			me.pax += (dp > 0) ? math.min(dp, paxRate * dt) : math.max(dp, -paxRate * dt);
			var dc = me.cargoTargetKg - me.cargoKg;
			me.cargoKg += (dc > 0) ? math.min(dc, cargoRate * dt) : math.max(dc, -cargoRate * dt);
			me.applyPayload();
			if (math.abs(me.paxTarget - me.pax) < 0.01 and math.abs(me.cargoTargetKg - me.cargoKg) < 0.5) {
				me.pax = me.paxTarget;
				me.cargoKg = me.cargoTargetKg;
				me.applyPayload();
				var was = me.mode;
				me.mode = "idle";
				Ground.servicesFor("done");
				if (was == "boarding") {
					msg("Boarding abgeschlossen: " ~ me.pax ~ " PAX. Loadsheet (ZFW/ZFWCG) in MCDU INIT B");
					settimer(func { GroundOps.toMcdu(GroundOps.fuelling == 0); }, 1.5);
				} else {
					msg("Deboarding abgeschlossen");
				}
			} else {
				busy = 1;
			}
		}
		if (me.fuelling == 1) {
			var fob = fuelTotalKg();
			var rate = (me.speed() == "fast") ? 250 : 15; # kg/s
			var target = math.min(me.fuelTargetKg, maxFuelKg());
			if (target - fob <= rate * dt) {
				setFuelKg(target);
				me.fuelling = 0;
				msg("Betankung abgeschlossen: " ~ fmtW(target) ~ " " ~ wtUnit());
			} else {
				setFuelKg(fob + rate * dt);
				busy = 1;
			}
		} elsif (me.fuelling == 2) {
			if (getprop("/systems/fuel/refuel/refuelling") or getprop("/services/fuel-truck/operate")) {
				busy = 1;
			} else {
				me.fuelling = 0;
				setprop("/services/fuel-truck/connect", 0);
				setprop("/services/fuel-truck/enable", 0);
				msg("Betankung abgeschlossen: " ~ fmtW(fuelTotalKg()) ~ " " ~ wtUnit());
			}
		}
		if (!busy) me._timer.stop();
		GroundDialog.redraw();
	},
	# actual weights of the aircraft
	actual: func {
		var gwKg = (getprop("/fdm/jsbsim/inertia/weight-lbs") or 0) * LB2KG;
		var fob = fuelTotalKg();
		return {gw: gwKg, fob: fob, zfw: gwKg - fob, zfwcg: getprop("/fdm/jsbsim/inertia/zfwcg-percent-mac") or 0, cg: getprop("/fdm/jsbsim/inertia/cg-percent-mac") or 0};
	},
	# loadsheet values into MCDU INIT B (FMGC weights are 1000 LB)
	toMcdu: func(setBlock) {
		var a = me.actual();
		if (a.zfw < 30000 or a.zfw > 80000) return;
		var f = fmgc.FMGCInternal;
		f.zfw = math.round(a.zfw * KG2LB / 100) / 10;
		f.zfwSet = 1;
		var cg = math.round(a.zfwcg * 10) / 10;
		if (cg >= 8 and cg <= 45) {
			f.zfwcg = cg;
			f.zfwcgSet = 1;
		}
		if (setBlock or !f.blockSet) {
			f.block = math.round(a.fob * KG2LB / 100) / 10;
			f.blockSet = 1;
		}
		f.tow = f.zfw + f.block - f.taxiFuel;
		f.fuelRequest = 1;
		f.fuelCalculating = 1;
		fmgc.fuelCalculating.setValue(1);
		f.blockCalculating = 0;
		fmgc.blockCalculating.setValue(0);
		f.blockConfirmed = 1;
		for (var i = 0; i < 2; i += 1) call(func { canvas_mcdu.pageSwitch[i].setBoolValue(0); }, [], nil, {}, var err = []);
	},
};

var onGroundStopped = func {
	return (getprop("/gear/gear[1]/wow") or 0) and (getprop("/velocities/groundspeed-kt") or 0) < 2;
}

#################################
# Doors, stairs, trucks         #
#################################

var Ground = {
	door: func(name, open) {
		var d = libraries[name];
		if (d == nil) return;
		var pos = getprop("/sim/model/door-positions/" ~ name ~ "/position-norm") or 0;
		if (open and pos < 0.5) d.open();
		if (!open and pos > 0.5) d.close();
	},
	servicesFor: func(phase) {
		if (phase == "boarding") {
			if (!Jetway.docked()) {
				setprop("/services/stairs/l1", 1);
				setprop("/services/stairs/l4", 1);
				me.door("doorl4", 1);
			}
			me.door("doorl1", 1);
			setprop("/services/baggage/enable", 1);
			setprop("/services/catering/enable", 1);
			setprop("/services/catering-rear/enable", 1);
			me.door("cargofwd", 1);
			me.door("cargoaft", 1);
			me.door("cargobulk", 1);
			me.door("doorr1", 1);
			me.door("doorr4", 1);
		} elsif (phase == "done") {
			setprop("/services/baggage/enable", 0);
			setprop("/services/catering/enable", 0);
			setprop("/services/catering-rear/enable", 0);
			me.door("cargofwd", 0);
			me.door("cargoaft", 0);
			me.door("cargobulk", 0);
			me.door("doorr1", 0);
			me.door("doorr4", 0);
		}
	},
	# ready for pushback: all doors closed, stairs / trucks / jetway away
	readyForDeparture: func {
		GroundOps.stopAll();
		if (Jetway.docked()) Jetway.toggle();
		foreach (var s; ["stairs/l1", "stairs/l4", "baggage/enable", "catering/enable", "catering-rear/enable", "fuel-truck/connect", "fuel-truck/enable"]) {
			setprop("/services/" ~ s, 0);
		}
		foreach (var d; ["doorl1", "doorl4", "doorr1", "doorr4", "cargofwd", "cargoaft", "cargobulk"]) me.door(d, 0);
		msg("Abfahrbereit: Tueren zu, Jetway/Treppen/Fahrzeuge weg");
	},
};

#################################
# Jetway (FlightGear jetways)   #
#################################

var Jetway = {
	current: nil,   # index into jetways.jetways of the docked one
	doorCoord: func {
		var door = props.globals.getNode("/sim/model/door[0]");
		if (door == nil) return nil;
		var coord = geo.aircraft_position();
		var heading = getprop("/orientation/heading-deg");
		coord.apply_course_distance(heading, -door.getChild("position-x-m").getValue());
		coord.apply_course_distance(heading + 90, door.getChild("position-y-m").getValue());
		return coord;
	},
	available: func {
		return contains(globals, "jetways") and getprop("/nasal/jetways/enabled");
	},
	docked: func {
		if (me.current == nil or !me.available()) return 0;
		var jw = jetways.jetways;
		if (me.current >= size(jw) or jw[me.current] == nil) { me.current = nil; return 0; }
		return jw[me.current].extended;
	},
	# nearest jetway for door 1 that can reach the door
	nearest: func {
		if (!me.available()) return nil;
		var dc = me.doorCoord();
		if (dc == nil) return nil;
		var best = nil;
		var bestDist = 45; # m: jetway base to door
		forindex (var k; jetways.jetways) {
			var j = jetways.jetways[k];
			if (j == nil or j.door != 0) continue;
			var c = geo.Coord.new();
			c.set_latlon(j.lat, j.lon);
			var d = c.distance_to(dc);
			if (d < bestDist) { best = k; bestDist = d; }
		}
		return best;
	},
	toggle: func {
		if (!me.available()) { msg("Jetways sind in FlightGear ausgeschaltet"); return; }
		if (me.docked()) {
			Ground.door("doorl1", 0);
			var k = me.current;
			settimer(func { jetways.toggle_jetway(k); }, 4); # close the door, then retract
			me.current = nil;
			msg("Jetway wird geloest");
			return;
		}
		if (!onGroundStopped()) { msg("Jetway nur im Stand"); return; }
		var k = me.nearest();
		if (k == nil) {
			msg("Kein Jetway in Reichweite - Treppen L1 + L4 werden verwendet");
			setprop("/services/stairs/l1", 1);
			setprop("/services/stairs/l4", 1);
			return;
		}
		setprop("/services/stairs/l1", 0);
		jetways.toggle_jetway(k);
		me.current = k;
		settimer(func { if (Jetway.docked()) Ground.door("doorl1", 1); }, 14); # door opens when the jetway is on
		msg("Jetway " ~ (jetways.jetways[k].gate or "") ~ " dockt an Tuer L1 an");
	},
};

#################################
# Window                        #
#################################

var GroundDialog = {
	W: 480,
	H: 640,
	win: nil,
	cv: nil,
	root: nil,
	buttons: [],
	toggle: func {
		if (me.win != nil) me.close(); else me.open();
	},
	open: func {
		if (me.win != nil) { me.redraw(); return; }
		me.win = canvas.Window.new([me.W, me.H], "dialog").set("title", "A320 Bodenabfertigung");
		me.win.del = func() {
			GroundDialog.win = nil;
			call(canvas.Window.del, [], me);
		};
		me.cv = me.win.createCanvas().set("background", "#2b2e33");
		me.root = me.cv.createGroup();
		me.cv.addEventListener("click", func(e) { GroundDialog._click(e); });
		me.redraw();
	},
	close: func { if (me.win != nil) me.win.del(); },
	_text: func(x, y, t, size = 13, col = "#d8dce2", align = "left-center", bold = 0) {
		return me.root.createChild("text").setText(t).setFont(bold ? "LiberationFonts/LiberationSans-Bold.ttf" : "LiberationFonts/LiberationSans-Regular.ttf")
			.setFontSize(size).setColor(col).setAlignment(align).setTranslation(x, y);
	},
	_btn: func(x, y, w, h, label, action, enabled = 1, active = 0) {
		var fill = active ? "#2f6f9f" : (enabled ? "#4a5058" : "#363a40");
		me.root.createChild("path").rect(x, y, w, h, {"border-radius": 4}).setColorFill(fill).setColor("#6b737d").setStrokeLineWidth(1);
		me._text(x + w / 2, y + h / 2 + 1, label, 12, enabled ? "#f0f0f0" : "#80868e", "center-center", 1);
		if (enabled) append(me.buttons, {x: x, y: y, w: w, h: h, f: action});
	},
	_header: func(y, t) {
		me._text(12, y, t, 14, "#ffcc55", "left-center", 1);
		me.root.createChild("path").moveTo(12, y + 11).lineTo(me.W - 12, y + 11).setColor("#4a5058").setStrokeLineWidth(1);
	},
	_bar: func(x, y, w, frac) {
		me.root.createChild("path").rect(x, y, w, 8).setColorFill("#1d1f23");
		me.root.createChild("path").rect(x, y, math.clamp(frac, 0, 1) * w, 8).setColorFill("#4fb36b");
	},
	# row with value and +/- steps
	_stepper: func(y, label, value, steps, f) {
		me._text(12, y, label, 13);
		me._text(170, y, value, 14, "#ffffff", "left-center", 1);
		var x = me.W - 12 - size(steps) * 46;
		foreach (var s; steps) {
			var st = s;
			me._btn(x, y - 11, 42, 22, (s > 0 ? "+" : "") ~ s, func { f(st); });
			x += 46;
		}
	},
	redraw: func {
		if (me.win == nil) return;
		me.root.removeAllChildren();
		me.buttons = [];
		var g = GroundOps;
		var kg = useKg();
		var u = wtUnit();
		var stepW = kg ? 1 : LB2KG; # steps are entered in the display unit
		var y = 22;

		me._header(y, "Ladeplan" ~ (g.ofpLoaded ? "  (SimBrief " ~ g.ofpInfo ~ ")" : ""));
		y += 30;
		me._btn(12, y - 12, 150, 24, "SimBrief-Werte laden", func { GroundOps.loadOfpFile(); GroundDialog.redraw(); });
		me._btn(170, y - 12, me.W - 182, 24, "SimBrief-Import belaedt sofort: " ~ (optSimbriefInstant.getBoolValue() ? "AN" : "AUS"),
			func { optSimbriefInstant.setBoolValue(!optSimbriefInstant.getBoolValue()); saveOptions(); GroundDialog.redraw(); });
		y += 34;
		me._stepper(y, "Passagiere", sprintf("%d", g.paxTarget), [-10, -1, 1, 10],
			func(s) { GroundOps.paxTarget = math.clamp(GroundOps.paxTarget + s, 0, MAX_PAX); GroundDialog.redraw(); });
		y += 30;
		me._stepper(y, "Fracht + Gepaeck " ~ u, fmtW(g.cargoTargetKg), [-500, -100, 100, 500],
			func(s) { GroundOps.cargoTargetKg = math.clamp(GroundOps.cargoTargetKg + s * stepW, 0, CARGO_MAX_KG[0] + CARGO_MAX_KG[1] + CARGO_MAX_KG[2]); GroundDialog.redraw(); });
		y += 30;
		me._stepper(y, "Treibstoff " ~ u, fmtW(g.fuelTargetKg), [-1000, -100, 100, 1000],
			func(s) { GroundOps.fuelTargetKg = math.clamp(GroundOps.fuelTargetKg + s * stepW, 0, maxFuelKg()); GroundDialog.redraw(); });
		y += 34;
		me._text(12, y, "Tempo", 13);
		var sp = g.speed();
		me._btn(170, y - 12, 92, 24, "Realistisch", func { optSpeed.setValue("real"); saveOptions(); GroundDialog.redraw(); }, 1, sp == "real");
		me._btn(268, y - 12, 92, 24, "Schnell", func { optSpeed.setValue("fast"); saveOptions(); GroundDialog.redraw(); }, 1, sp == "fast");
		me._btn(366, y - 12, 102, 24, "Sofort", func { optSpeed.setValue("instant"); saveOptions(); GroundDialog.redraw(); }, 1, sp == "instant");

		y += 40;
		me._header(y, "Boarding und Betanken");
		y += 30;
		var busy = (g.mode != "idle");
		me._btn(12, y - 12, 110, 26, g.mode == "boarding" ? "Pause" : "Boarding", func {
			if (GroundOps.mode == "boarding") GroundOps.pause(); else GroundOps.startBoarding();
			GroundDialog.redraw();
		}, 1, g.mode == "boarding");
		me._btn(128, y - 12, 110, 26, "Deboarding", func { GroundOps.startDeboarding(); GroundDialog.redraw(); }, !busy, g.mode == "deboarding");
		me._btn(244, y - 12, 110, 26, g.fuelling ? "Tankt ..." : "Betanken", func { GroundOps.startFuel(); GroundDialog.redraw(); }, !g.fuelling, g.fuelling);
		me._btn(360, y - 12, 108, 26, "Alles sofort", func { GroundOps.instantAll(); GroundDialog.redraw(); }, 1);
		y += 32;
		me._text(12, y, sprintf("Passagiere an Bord: %d / %d", math.round(g.pax), g.paxTarget), 13);
		me._bar(260, y - 4, me.W - 272, g.paxTarget > 0 ? g.pax / g.paxTarget : (g.pax > 0 ? 0 : 1));
		y += 22;
		me._text(12, y, "Fracht geladen: " ~ fmtW(g.cargoKg) ~ " / " ~ fmtW(g.cargoTargetKg) ~ " " ~ u, 13);
		me._bar(260, y - 4, me.W - 272, g.cargoTargetKg > 0 ? g.cargoKg / g.cargoTargetKg : 1);
		y += 22;
		var fob = fuelTotalKg();
		me._text(12, y, "Treibstoff: " ~ fmtW(fob) ~ " / " ~ fmtW(g.fuelTargetKg) ~ " " ~ u, 13);
		me._bar(260, y - 4, me.W - 272, g.fuelTargetKg > 0 ? fob / g.fuelTargetKg : 1);

		y += 34;
		me._header(y, "Gate");
		y += 30;
		var jwOk = Jetway.available();
		me._btn(12, y - 12, 150, 26, Jetway.docked() ? "Jetway loesen" : "Jetway andocken", func { Jetway.toggle(); GroundDialog.redraw(); }, jwOk, Jetway.docked());
		var st = getprop("/services/stairs/l1") or getprop("/services/stairs/l4");
		me._btn(168, y - 12, 140, 26, st ? "Treppen weg" : "Treppen L1 + L4", func {
			var on = !(getprop("/services/stairs/l1") or getprop("/services/stairs/l4"));
			setprop("/services/stairs/l1", on);
			setprop("/services/stairs/l4", on);
			GroundDialog.redraw();
		}, 1, st);
		var l1 = (getprop("/sim/model/door-positions/doorl1/position-norm") or 0) > 0.5;
		me._btn(314, y - 12, 154, 26, l1 ? "Tuer L1 schliessen" : "Tuer L1 oeffnen", func {
			Ground.door("doorl1", !((getprop("/sim/model/door-positions/doorl1/position-norm") or 0) > 0.5));
			settimer(func { GroundDialog.redraw(); }, 0.3);
		}, 1, l1);
		y += 32;
		me._btn(12, y - 12, 220, 26, "Abfahrbereit (alles schliessen)", func { Ground.readyForDeparture(); GroundDialog.redraw(); }, 1);
		me._btn(238, y - 12, 230, 26, "Mehr: Ground Services (GPU, Air ...)", func { acconfig.groundservices_dlg.open(); }, 1);
		if (!jwOk) {
			y += 22;
			me._text(12, y, "Jetways sind in FlightGear ausgeschaltet (Ansicht > Jetways)", 11, "#c89b5a");
		}

		y += 34;
		me._header(y, "Gewichte (aktuell)");
		y += 26;
		var a = g.actual();
		me._text(12, y, "ZFW " ~ fmtW(a.zfw) ~ " " ~ u ~ "    ZFWCG " ~ sprintf("%.1f", a.zfwcg) ~ " %", 13, "#ffffff");
		y += 20;
		me._text(12, y, "GW " ~ fmtW(a.gw) ~ " " ~ u ~ "    CG " ~ sprintf("%.1f", a.cg) ~ " %    FOB " ~ fmtW(a.fob) ~ " " ~ u, 13, "#ffffff");
		y += 30;
		me._btn(12, y - 12, 300, 26, "ZFW / ZFWCG / BLOCK in MCDU (INIT B)", func { GroundOps.toMcdu(1); msg("ZFW/ZFWCG/BLOCK in MCDU eingetragen"); }, 1);

		y += 34;
		me._text(12, y, statusNode.getValue(), 12, "#9fd3ff");
	},
	_click: func(e) {
		var x = e.localX;
		var y = e.localY;
		if (x == nil) x = e.clientX;
		if (y == nil) y = e.clientY;
		foreach (var b; me.buttons) {
			if (x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h) {
				b.f();
				return;
			}
		}
	},
};

var dialogTimer = maketimer(1, func { GroundDialog.redraw(); });
dialogTimer.start();

setlistener("/sim/signals/fdm-initialized", func {
	settimer(func { GroundOps.init(); }, 2);
});
