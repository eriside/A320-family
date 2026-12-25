# A3XX FMGC Holding Pattern (custom, modelled after the FBW A32NX)
#
# - Hold definitions are stored per flight plan (0/1 = temporary, 2 = active), keyed by waypoint ident:
#     { crs: inbound course (magnetic, deg), left: 0/1, time: leg time (min), dist: leg distance (nm),
#       isDist: 0/1, computed: 0/1 }
# - Guidance: when the active TO waypoint has a hold and the aircraft reaches the fix, the hold is
#   entered (direct / teardrop / parallel entry like the FBW / ICAO sectors) and flown until IMM EXIT.
#   The hold supplies course + cross track to the LNAV (see fmgc-drivers.xml "LNAV ... Select").
# - Default (COMPUTED) hold: inbound course = F-PLN leg course into the fix, R turn,
#   1.0 min at/below FL140, 1.5 min above (ICAO / FBW).

var HoldDB = {
	plans: [{}, {}, {}],

	get: func(plan, ident) {
		if (ident == nil or !contains(me.plans[plan], ident)) return nil;
		return me.plans[plan][ident];
	},
	set: func(plan, ident, h) {
		me.plans[plan][ident] = h;
		Hold.updateDisplay();
	},
	remove: func(plan, ident) {
		if (contains(me.plans[plan], ident)) {
			delete(me.plans[plan], ident);
			Hold.updateDisplay();
		}
	},
	copyPlan: func(from, to) {
		var n = {};
		foreach (var k; keys(me.plans[from])) {
			var h = me.plans[from][k];
			n[k] = {crs: h.crs, left: h.left, time: h.time, dist: h.dist, isDist: h.isDist, computed: h.computed};
		}
		me.plans[to] = n;
		Hold.updateDisplay();
	},
	clear: func(plan) {
		me.plans[plan] = {};
		Hold.updateDisplay();
	},
	defaultTime: func() {
		return (pts.Instrumentation.Altimeter.indicatedFt.getValue() > 14000) ? 1.5 : 1.0;
	},
	# Build a COMPUTED hold for waypoint index idx of plan
	computed: func(plan, idx) {
		var fp = flightPlanController.flightplans[plan];
		var wp = fp.getWP(idx);
		if (wp == nil) return nil;
		var crs = nil;
		if (wp.fly_type == "Hold") {
			crs = wp.hold_inbound_radial;
			return {crs: geo.normdeg(math.round(crs)), left: wp.hold_is_left_handed, time: 1.0, dist: 0, isDist: 0, computed: 0};
		}
		var trueCrs = wp.leg_bearing;
		if (trueCrs == nil or idx == 0) {
			trueCrs = courseAndDistance(wp)[0];
		}
		crs = geo.normdeg(math.round(trueCrs - magvar(wp.lat, wp.lon)));
		return {crs: crs, left: 0, time: me.defaultTime(), dist: 0, isDist: 0, computed: 1};
	},
};

var Hold = {
	# Output nodes for LNAV and ND
	activeNode: props.globals.initNode("/FMGC/hold/active", 0, "BOOL"),       # guidance is flying the hold
	crsNode: props.globals.initNode("/FMGC/hold/crs-deg", 0, "DOUBLE"),        # desired true track
	xtkNode: props.globals.initNode("/FMGC/hold/xtk-nm", 0, "DOUBLE"),         # cross track error (+ = left of track)
	stateNode: props.globals.initNode("/FMGC/hold/state", "", "STRING"),
	exitNode: props.globals.initNode("/FMGC/hold/exit", 0, "BOOL"),
	versionNode: props.globals.initNode("/FMGC/hold/version", 0, "INT"),

	state: "",
	ident: nil,
	fix: nil,
	h: nil,
	turnDir: 1,        # +1 right, -1 left
	turnEnd: 0,
	afterTurn: "",
	legStart: nil,
	legLen: 0,
	exitRequested: 0,
	lastIdx: -1,
	lastDist: 999,

	trueCrs: func() {
		return geo.normdeg(me.h.crs + magvar(me.fix.lat(), me.fix.lon()));
	},
	side: func() {
		return me.h.left ? -1 : 1;
	},
	gsKt: func() {
		return math.max(pts.Velocities.groundspeedKt.getValue(), 150);
	},
	turnRadiusNm: func() {
		var v = me.gsKt() * 0.514444;
		return v * v / (9.81 * math.tan(25 * D2R)) / 1852;
	},
	legLengthNm: func() {
		if (me.h.isDist and me.h.dist > 0) return me.h.dist;
		return me.h.time / 60 * me.gsKt();
	},
	track: func() {
		var t = getprop("/orientation/track-deg");
		if (t == nil) t = pts.Orientation.heading.getValue();
		return t;
	},
	# cross track of pos to the line through p along course c (+ = left of track)
	xtk: func(pos, p, c) {
		var brg = p.course_to(pos);
		var d = p.distance_to(pos) / 1852;
		return -d * math.sin((brg - c) * D2R);
	},
	# along track distance of pos from p along course c
	atk: func(pos, p, c) {
		var brg = p.course_to(pos);
		var d = p.distance_to(pos) / 1852;
		return d * math.cos((brg - c) * D2R);
	},

	startTurn: func(dir, endTrack, after) {
		me.turnDir = dir;
		me.turnEnd = geo.normdeg(endTrack);
		me.afterTurn = after;
		me.setState("TURN");
	},
	setState: func(s) {
		me.state = s;
		me.stateNode.setValue(s);
	},

	enter: func() {
		var c = me.trueCrs();
		var entryTrack = me.track();
		var diff = geo.normdeg180(c - entryTrack);
		var entry = "DIRECT";
		if (!me.h.left) {
			if (diff > -120 and diff < 70) entry = "DIRECT";
			elsif (diff > 0) entry = "PARALLEL";
			else entry = "TEARDROP";
		} else {
			if (diff > -70 and diff < 120) entry = "DIRECT";
			elsif (diff < 0) entry = "PARALLEL";
			else entry = "TEARDROP";
		}
		me.activeNode.setBoolValue(1);
		me.exitRequested = 0;
		me.exitNode.setBoolValue(0);
		print("FMGC HOLD: entering hold at " ~ me.ident ~ " (" ~ entry ~ " entry), inbound " ~ me.h.crs);
		if (entry == "DIRECT") {
			me.startTurn(me.side(), c + 180, "OUTBOUND");
		} elsif (entry == "TEARDROP") {
			var tdTrack = c + 180 - 30 * me.side();
			var dir = (geo.normdeg180(tdTrack - entryTrack) >= 0) ? 1 : -1;
			me.legStart = geo.Coord.new(me.fix);
			me.startTurn(dir, tdTrack, "TEARDROP");
		} else {
			var dir = (geo.normdeg180(c + 180 - entryTrack) >= 0) ? 1 : -1;
			me.legStart = geo.Coord.new(me.fix);
			me.startTurn(dir, c + 180, "PARALLEL");
		}
	},

	finish: func(sequence) {
		print("FMGC HOLD: leaving hold at " ~ (me.ident == nil ? "?" : me.ident));
		var ident = me.ident;
		me.activeNode.setBoolValue(0);
		me.exitNode.setBoolValue(0);
		me.exitRequested = 0;
		me.setState("");
		me.h = nil;
		if (ident != nil) {
			HoldDB.remove(2, ident);
			foreach (var n; [0, 1]) {
				if (flightPlanController.temporaryFlag[n]) HoldDB.remove(n, ident);
			}
		}
		me.ident = nil;
		if (sequence) {
			flightPlanController.autoSequencing();
		}
	},

	immExit: func() {
		if (!me.activeNode.getBoolValue()) return 0;
		me.exitRequested = 1;
		me.exitNode.setBoolValue(1);
		if (me.state != "INBOUND") {
			# FBW: IMM EXIT -> turn back to the hold fix immediately (in the hold direction) and exit there
			var brg = geo.aircraft_position().course_to(me.fix);
			me.startTurn(me.side(), brg, "TOFIX");
		}
		me.updateDisplay();
		return 1;
	},
	resume: func() {
		if (!me.activeNode.getBoolValue() or !me.exitRequested) return 0;
		me.exitRequested = 0;
		me.exitNode.setBoolValue(0);
		me.updateDisplay();
		return 1;
	},

	# Is waypoint sequencing of the active plan blocked by a hold at the current TO waypoint?
	blocksSequencing: func() {
		if (me.activeNode.getBoolValue()) return 1;
		var wp = flightPlanController.flightplans[2].getWP(flightPlanController.currentToWptIndex.getValue());
		if (wp == nil) return 0;
		return HoldDB.get(2, wp.id) != nil;
	},

	update: func() {
		var fp = flightPlanController.flightplans[2];
		var idx = flightPlanController.currentToWptIndex.getValue();
		var wp = fp.getWP(idx);
		var pos = geo.aircraft_position();

		if (!me.activeNode.getBoolValue()) {
			if (wp == nil or !flightPlanController.active.getBoolValue()) return;
			var h = HoldDB.get(2, wp.id);
			if (h == nil) { me.lastIdx = idx; return; }
			var fix = geo.Coord.new().set_latlon(wp.wp_lat, wp.wp_lon);
			var d = pos.distance_to(fix) / 1852;
			if (idx != me.lastIdx) { me.lastDist = 999; me.lastIdx = idx; }
			var behind = abs(geo.normdeg180(pos.course_to(fix) - me.track())) > 90;
			if (pts.Gear.wow[0].getValue()) return;
			if (d < 0.3 or (d < 2.0 and behind) or (d < 2.0 and d > me.lastDist + 0.01)) {
				me.ident = wp.id;
				me.fix = fix;
				me.h = h;
				me.enter();
			}
			me.lastDist = d;
			if (!me.activeNode.getBoolValue()) return;
		}

		# TO waypoint changed (DIR TO, F-PLN edit) or hold deleted -> stop holding, no sequencing
		var hNew = HoldDB.get(2, me.ident);
		if (wp == nil or wp.id != me.ident or hNew == nil or !flightPlanController.active.getBoolValue()) {
			me.finish(0);
			return;
		}
		# hold data may have been edited (HOLD page) - pick up changes
		me.h = hNew;

		var c = me.trueCrs();
		var s = me.side();
		var r = me.turnRadiusNm();
		var L = me.legLengthNm();
		var trk = me.track();
		var crsOut = trk;
		var xtkOut = 0;

		if (me.state == "TURN") {
			crsOut = trk + 30 * me.turnDir;
			xtkOut = 0;
			if (me.afterTurn == "TOFIX") me.turnEnd = pos.course_to(me.fix);
			if (abs(geo.normdeg180(me.turnEnd - trk)) < 15) {
				me.setState(me.afterTurn);
			}
		}

		if (me.state == "OUTBOUND") {
			# outbound leg: parallel to the inbound course, 2r on the holding side
			var abeam = geo.Coord.new(me.fix).apply_course_distance(c + 90 * s, 2 * r * 1852);
			crsOut = c + 180;
			xtkOut = me.xtk(pos, abeam, c + 180);
			if (me.atk(pos, abeam, c + 180) >= L) {
				me.startTurn(s, c, "INBOUND");
			}
		} elsif (me.state == "INBOUND") {
			crsOut = c;
			xtkOut = me.xtk(pos, me.fix, c);
			if (me.atk(pos, me.fix, c) >= -0.05) {
				if (me.exitRequested) {
					me.finish(1);
					return;
				}
				me.startTurn(s, c + 180, "OUTBOUND");
			}
		} elsif (me.state == "TEARDROP") {
			var tdTrack = c + 180 - 30 * s;
			crsOut = tdTrack;
			xtkOut = me.xtk(pos, me.legStart, tdTrack);
			if (me.atk(pos, me.legStart, tdTrack) >= L) {
				me.startTurn(s, c, "INBOUND");
			}
		} elsif (me.state == "PARALLEL") {
			crsOut = c + 180;
			xtkOut = me.xtk(pos, me.fix, c + 180);
			if (me.atk(pos, me.fix, c + 180) >= L) {
				# turn towards the holding side (opposite direction) to intercept back to the fix
				me.startTurn(-s, c - 45 * s, "TOFIX");
			}
		} elsif (me.state == "TOFIX") {
			crsOut = pos.course_to(me.fix);
			xtkOut = 0;
			var d = pos.distance_to(me.fix) / 1852;
			var behind = abs(geo.normdeg180(crsOut - trk)) > 90;
			if (d < 0.3 or (d < 2.0 and behind)) {
				if (me.exitRequested) {
					me.finish(1);
					return;
				}
				me.startTurn(s, c + 180, "OUTBOUND");
			}
		}

		me.crsNode.setValue(geo.normdeg(crsOut));
		me.xtkNode.setValue(math.clamp(xtkOut, -5, 5));
	},

	# Racetrack points for the ND (active plan holds = green, temporary = yellow)
	updateDisplay: func() {
		var root = props.globals.getNode("/FMGC/hold/display", 1);
		root.removeChildren("pattern");
		var count = 0;
		foreach (var plan; [2, 0, 1]) {
			if (plan != 2 and !flightPlanController.temporaryFlag[plan]) continue;
			var fp = flightPlanController.flightplans[plan];
			foreach (var ident; keys(HoldDB.plans[plan])) {
				var h = HoldDB.plans[plan][ident];
				var fix = nil;
				for (var i = 0; i < fp.getPlanSize(); i += 1) {
					var w = fp.getWP(i);
					if (w != nil and w.id == ident) {
						fix = geo.Coord.new().set_latlon(w.wp_lat, w.wp_lon);
						break;
					}
				}
				if (fix == nil) continue;
				var node = root.getChild("pattern", count, 1);
				node.setValue("type", plan == 2 ? "active" : "temporary");
				node.setValue("exit", (plan == 2 and me.exitRequested and me.ident == ident) ? 1 : 0);
				var c = geo.normdeg(h.crs + magvar(fix.lat(), fix.lon()));
				var s = h.left ? -1 : 1;
				var r = me.turnRadiusNm();
				var L = (h.isDist and h.dist > 0) ? h.dist : h.time / 60 * me.gsKt();
				var pts_ = [];
				# outbound turn around centre O1 (abeam fix)
				var o1 = geo.Coord.new(fix).apply_course_distance(c + 90 * s, r * 1852);
				for (var a = 0; a <= 180; a += 7.5) {
					append(pts_, geo.Coord.new(o1).apply_course_distance(c - 90 * s + a * s, r * 1852));
				}
				# inbound turn around centre O2 (end of outbound leg)
				var o2 = geo.Coord.new(o1).apply_course_distance(c + 180, L * 1852);
				for (var a = 0; a <= 180; a += 7.5) {
					append(pts_, geo.Coord.new(o2).apply_course_distance(c + 90 * s + a * s, r * 1852));
				}
				append(pts_, geo.Coord.new(fix));
				var j = 0;
				foreach (var p; pts_) {
					var pn = node.getChild("point", j, 1);
					pn.setValue("lat", p.lat());
					pn.setValue("lon", p.lon());
					j += 1;
				}
				count += 1;
			}
		}
		me.versionNode.setValue(me.versionNode.getValue() + 1);
	},
};

var holdTimer = maketimer(0.1, func() {
	call(func Hold.update(), nil, nil, nil, var err = []);
	if (size(err)) {
		print("FMGC HOLD error: " ~ err[0]);
		for (var i = 1; i < size(err); i += 2) print("  at " ~ err[i] ~ ":" ~ err[i + 1]);
	}
});
var holdDisplayTimer = maketimer(5, func() {
	# turn radius / leg length depend on ground speed: refresh ND drawing
	if (size(keys(HoldDB.plans[2])) or flightPlanController.temporaryFlag[0] or flightPlanController.temporaryFlag[1]) {
		Hold.updateDisplay();
	}
});
setlistener("/sim/signals/fdm-initialized", func {
	holdTimer.start();
	holdDisplayTimer.start();
}, 1, 0);

# Holding speed (FBW: max endurance ~ green dot, limited by ICAO holding speeds)
var holdSpeedKt = func() {
	var alt = pts.Instrumentation.Altimeter.indicatedFt.getValue();
	var icao = alt <= 14000 ? 230 : (alt <= 20000 ? 240 : 265);
	var gd = FMGCInternal.clean;
	if (gd == nil or gd < 150) gd = 210;
	return math.min(icao, gd);
};
# Hold speed applies when in the hold or approaching the hold fix (within the deceleration distance)
var holdSpeedActive = func() {
	if (Hold.activeNode.getBoolValue()) return 1;
	var fp = flightPlanController.flightplans[2];
	var wp = fp.getWP(flightPlanController.currentToWptIndex.getValue());
	if (wp == nil or HoldDB.get(2, wp.id) == nil) return 0;
	var d = courseAndDistance(wp)[1];
	return d <= 8;
};
