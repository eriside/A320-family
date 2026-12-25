# A3XX cockpit printer (custom, modelled on the FlyByWire A32NX printer)
# Thermal printer on the aft pedestal (powered by AC BUS 1). Prints:
#  - MCDU: ATIS (PRINT / auto), ACARS / WX uplinks (PRINT / auto), FLT LOG, SENSORS,
#          AOC CONFIG, DATA > PRINT FUNCTION (F-PLN INIT, TO DATA, ACTIVE F-PLN, auto at engine start)
#  - DCDU PRINT button (current CPDLC / telex message, e.g. PDC), Hoppie telex auto print
#  - AIDS PRINT button on the pedestal (A/C status report)
# Printouts are kept (last 30) and shown on paper in a window: menu A320 > Printer,
# or by clicking the paper in the cockpit.

var PRINTER_COLS = 34;
var KG_PER_LB = 0.4535924;

var printerNode = props.globals.getNode("/instrumentation/printer", 1);
var printerPrinting = printerNode.initNode("printing", 0, "BOOL");
var printerSerial = printerNode.initNode("serial", 0, "INT"); # increments with every finished printout
var printerCount = printerNode.initNode("count", 0, "INT");   # printouts in the tray
var printerPaperOut = printerNode.initNode("paper-out-m", 0, "DOUBLE"); # paper sticking out of the printer (3D model)

# persisted settings (saved with the other aircraft options in Export/A320-family-config.xml)
var printerOpt = props.globals.getNode("/systems/acconfig/options/printer", 1);
var optPopup = printerOpt.initNode("popup-on-print", 1, "BOOL");
var optAutoAtis = printerOpt.initNode("auto-atis", 0, "BOOL");
var optAutoUplink = printerOpt.initNode("auto-uplink", 0, "BOOL");
var optAutoFplnInit = printerOpt.initNode("auto-fpln-init", 0, "BOOL");
var optAutoToData = printerOpt.initNode("auto-to-data", 0, "BOOL");

var saveOptions = func {
	call(func { acconfig.writeSettings(); }, [], nil, {}, var err = []);
}

var MONTHS = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"];

var utcHHMM = func {
	return sprintf("%02d%02d", getprop("/sim/time/utc/hour") or 0, getprop("/sim/time/utc/minute") or 0);
}

var utcDate = func {
	var m = (getprop("/sim/time/utc/month") or 1) - 1;
	return sprintf("%02d", getprop("/sim/time/utc/day") or 1) ~ MONTHS[math.clamp(m, 0, 11)] ~ right(sprintf("%d", getprop("/sim/time/utc/year") or 2000), 2);
}

# any value -> string ("" for nil / vectors / hashes / ghosts)
var toStr = func(v) {
	if (v == nil) return "";
	var t = typeof(v);
	if (t == "scalar") return v ~ "";
	return "";
}

# first n characters (Nasal left()/substr() return nil when the text is shorter than n)
var clip = func(s, n) {
	s = toStr(s);
	return (size(s) > n) ? substr(s, 0, n) : s;
}

var padRight = func(s, n) {
	s = toStr(s);
	while (size(s) < n) s ~= " ";
	return s;
}

# "LABEL ......... VALUE" style line, value right aligned
var kv = func(label, value) {
	label = toStr(label);
	value = toStr(value);
	var gap = PRINTER_COLS - size(label) - size(value);
	if (gap < 1) return label ~ " " ~ value;
	var s = label;
	for (var k = 0; k < gap; k += 1) s ~= " ";
	return s ~ value;
}

var rule = func(ch = "-") {
	var s = "";
	for (var k = 0; k < PRINTER_COLS; k += 1) s ~= ch;
	return s;
}

var center = func(s) {
	var n = int((PRINTER_COLS - size(s)) / 2);
	var out = "";
	for (var k = 0; k < n; k += 1) out ~= " ";
	return out ~ s;
}

# word wrap a text (keeps explicit line breaks)
var wrap = func(text, width = 0) {
	if (width <= 0) width = PRINTER_COLS;
	var out = [];
	text = toStr(text);
	if (text == "") return out;
	text = string.replace(text, "\r", "");
	foreach (var para; split("\n", text)) {
		var line = "";
		foreach (var word; split(" ", para)) {
			if (word == "") continue;
			while (size(word) > width) {
				if (line != "") { append(out, line); line = ""; }
				append(out, substr(word, 0, width));
				word = substr(word, width);
			}
			if (line == "") {
				line = word;
			} elsif (size(line) + 1 + size(word) <= width) {
				line ~= " " ~ word;
			} else {
				append(out, line);
				line = word;
			}
		}
		append(out, line);
	}
	# drop trailing empty lines
	while (size(out) > 0 and out[size(out) - 1] == "") pop(out);
	return out;
}

var flightNumber = func {
	if (fmgc.FMGCInternal.flightNumSet) return fmgc.FMGCInternal.flightNum;
	return "--------";
}

var registration = func {
	return getprop("/options/model-options/registration") or "------";
}

var Printer = {
	pages: [],      # finished / printing printouts, newest last
	queue: [],
	current: nil,   # printout being printed
	maxPages: 30,
	_timer: nil,
	powered: func {
		return (getprop("/systems/electrical/bus/ac-1") or 0) >= 110;
	},
	# title: first line of the body block, body: string or vector of strings (already formatted lines are kept)
	print: func(title, body, source = "") {
		if (!me.powered()) return 0;
		var lines = [];
		append(lines, rule("="));
		append(lines, kv("A320 ATSU", utcDate() ~ " " ~ utcHHMM() ~ "Z"));
		append(lines, kv(flightNumber(), registration()));
		append(lines, rule("="));
		if (title != nil and title != "") {
			foreach (var l; wrap(title)) append(lines, l);
			append(lines, rule("-"));
		}
		if (typeof(body) == "vector") {
			foreach (var b; body) {
				if (size(b ~ "") <= PRINTER_COLS) append(lines, b ~ "");
				else foreach (var l; wrap(b)) append(lines, l);
			}
		} else {
			foreach (var l; wrap(body)) append(lines, l);
		}
		append(lines, "");
		append(lines, center("-- END OF MESSAGE --"));
		var p = {title: (title != nil and title != "") ? title : "PRINTOUT", lines: lines, time: utcHHMM() ~ "Z", source: source, printed: 0, done: 0, taken: 0};
		append(me.queue, p);
		if (me.current == nil) me._next();
		return 1;
	},
	_next: func {
		if (size(me.queue) == 0) {
			me.current = nil;
			printerPrinting.setBoolValue(0);
			return;
		}
		me.current = me.queue[0];
		me.queue = subvec(me.queue, 1);
		append(me.pages, me.current);
		while (size(me.pages) > me.maxPages) me.pages = subvec(me.pages, 1);
		printerCount.setIntValue(size(me.pages));
		printerPrinting.setBoolValue(1);
		Paper.update();
		if (optPopup.getBoolValue()) PrinterDialog.open(1);
		PrinterDialog.showLatest();
		if (me._timer == nil) me._timer = maketimer(0.1, me, me._step);
		me._delay = 6; # paper feed start (0.6 s)
		me._timer.start();
	},
	_step: func {
		if (me.current == nil) { me._timer.stop(); return; }
		if (!me.powered()) { # power loss: stop, keep what is printed
			me.current.done = 1;
			me.current = nil;
			me.queue = [];
			printerPrinting.setBoolValue(0);
			me._timer.stop();
			PrinterDialog.redraw();
			Paper.update();
			return;
		}
		if (me._delay > 0) { me._delay -= 1; return; }
		me.current.printed = math.min(me.current.printed + 1, size(me.current.lines)); # ~10 lines/s
		if (me.current.printed >= size(me.current.lines)) {
			me.current.done = 1;
			printerSerial.setIntValue(printerSerial.getValue() + 1);
			me._timer.stop();
			PrinterDialog.redraw();
			Paper.update();
			settimer(func { Printer._next(); }, 0.4); # short pause between printouts
			return;
		}
		PrinterDialog.redraw();
		Paper.update();
	},
	remove: func(idx) {
		if (idx < 0 or idx >= size(me.pages)) return;
		if (me.pages[idx] == me.current) return; # still printing
		var v = [];
		forindex (var k; me.pages) if (k != idx) append(v, me.pages[k]);
		me.pages = v;
		printerCount.setIntValue(size(me.pages));
		Paper.update();
	},
	clear: func {
		var v = [];
		foreach (var p; me.pages) if (p == me.current) append(v, p);
		me.pages = v;
		printerCount.setIntValue(size(me.pages));
		Paper.update();
	},
};

# MCDU helper: print and show the usual message when the printer is not available
var mcduPrint = func(i, title, body, source = "MCDU") {
	if (Printer.print(title, body, source)) {
		return 1;
	}
	if (i != nil) mcdu.mcdu_message(i, "PRINTER NOT AVAILABLE");
	return 0;
}

###########
# Reports #
###########

var wtUnit = func {
	return getprop("/systems/acconfig/options/weight-kgs") ? "KG" : "LB";
}

# FMGC weights are in 1000 LB
var fmtWt = func(klbs, isSet = 1) {
	if (!isSet or klbs == nil) return "---.-";
	if (getprop("/systems/acconfig/options/weight-kgs")) return sprintf("%.1f", klbs * KG_PER_LB);
	return sprintf("%.1f", klbs);
}

var fmtTime = func(t) {
	if (t == nil or t == "") return "----";
	return t ~ "";
}

var fmtAlt = func(alt) {
	if (alt == nil or alt <= 0) return "";
	var ta = fmgc.FMGCInternal.transAlt or 18000;
	if (alt > ta) return sprintf("FL%03d", math.round(alt / 100));
	return sprintf("%d", alt);
}

# evaluate f() and return nil instead of a Nasal error (members missing on FG ghosts)
var safe = func(f) {
	var err = [];
	var v = call(f, [], nil, {}, err);
	if (size(err)) return nil;
	return v;
}

var activePlan = func {
	var err = [];
	var fp = call(func { return fmgc.flightPlanController.flightplans[2]; }, [], nil, {}, err);
	if (size(err)) return nil;
	return fp;
}

var routeLines = func(fromIdx = 0) {
	var lines = [];
	var fp = activePlan();
	if (fp == nil) return lines;
	var n = fp.getPlanSize();
	append(lines, padRight("WPT", 8) ~ padRight("VIA", 8) ~ padRight("ALT", 7) ~ padRight("SPD", 5) ~ "DIST");
	var total = 0;
	for (var k = 0; k < n; k += 1) {
		var wp = fp.getWP(k);
		if (wp == nil) continue;
		var name = wp.wp_name;
		var dist = safe(func { return wp.leg_distance; }) or 0;
		if (k > 0) total += dist;
		if (k < fromIdx) continue;
		if (name == "DISCONTINUITY") {
			append(lines, "---- F-PLN DISCONTINUITY ----");
			continue;
		}
		var via = toStr(safe(func { return wp.wp_parent_name; }));
		var alt = "";
		var a = safe(func { return wp.alt_cstr; });
		var at = safe(func { return wp.alt_cstr_type; });
		if (a != nil and a > 0 and at != nil and at != "" and at != "computed" and at != "computed_mach") {
			alt = (at == "above" ? "+" : (at == "below" ? "-" : "")) ~ fmtAlt(a);
		}
		var spd = "";
		var s = safe(func { return wp.speed_cstr; });
		var st = safe(func { return wp.speed_cstr_type; });
		if (s != nil and s > 0 and st != "computed" and st != "computed_mach") {
			spd = (s < 1 ? sprintf(".%02d", math.round(s * 100)) : sprintf("%d", s));
		}
		var d = (k == 0) ? "" : sprintf("%d", math.round(dist));
		append(lines, padRight(clip(name, 7), 8) ~ padRight(clip(via, 7), 8) ~ padRight(alt, 7) ~ padRight(spd, 5) ~ d);
	}
	append(lines, kv("TOTAL DIST", sprintf("%d NM", math.round(total))));
	return lines;
}

var procLines = func {
	var lines = [];
	var fp = activePlan();
	if (fp == nil) return lines;
	var dep = safe(func { return fp.departure; });
	var dest = safe(func { return fp.destination; });
	var drwy = safe(func { return fp.departure_runway; });
	var arwy = safe(func { return fp.destination_runway; });
	var sid = safe(func { return fp.sid; });
	var star = safe(func { return fp.star; });
	var appr = safe(func { return fp.approach; });
	append(lines, kv("DEP/RWY", (dep != nil ? dep.id : "----") ~ "/" ~ (drwy != nil ? drwy.id : "---")));
	append(lines, kv("SID", sid != nil ? sid.id : "NONE"));
	append(lines, kv("STAR", star != nil ? star.id : "NONE"));
	append(lines, kv("APPR", appr != nil ? appr.id : "NONE"));
	append(lines, kv("DEST/RWY", (dest != nil ? dest.id : "----") ~ "/" ~ (arwy != nil ? arwy.id : "---")));
	return lines;
}

var reportFplnInit = func {
	var f = fmgc.FMGCInternal;
	var u = wtUnit() ~ " x1000";
	var l = [];
	append(l, kv("FLT NBR", flightNumber()));
	append(l, kv("FROM/TO", f.toFromSet ? f.depApt ~ "/" ~ f.arrApt : "----/----"));
	append(l, kv("ALTN", f.altAirportSet ? f.altAirport : "NONE"));
	append(l, kv("CRZ FL/TEMP", f.crzSet ? sprintf("FL%03d/%d", f.crzFl, f.crzTemp) : "-----/---"));
	append(l, kv("COST INDEX", f.costIndexSet ? sprintf("%d", f.costIndex) : "---"));
	append(l, kv("TROPO", sprintf("%d", f.tropo)));
	append(l, "");
	append(l, "FUEL AND LOAD  (" ~ u ~ ")");
	append(l, kv("ZFW/ZFWCG", fmtWt(f.zfw, f.zfwSet) ~ "/" ~ (f.zfwcgSet ? sprintf("%.1f", f.zfwcg) : "--.-")));
	append(l, kv("BLOCK", fmtWt(f.block, f.blockSet)));
	append(l, kv("TAXI", fmtWt(f.taxiFuel)));
	append(l, kv("TRIP/TIME", fmtWt(f.tripFuel, f.tripFuel > 0) ~ "/" ~ fmtTime(f.tripTime)));
	append(l, kv("RTE RSV", fmtWt(f.rteRsv, f.rteRsv > 0)));
	append(l, kv("ALTN/TIME", fmtWt(f.altFuel, f.altFuel > 0) ~ "/" ~ fmtTime(f.altTime)));
	append(l, kv("FINAL/TIME", fmtWt(f.finalFuel, f.finalFuel > 0) ~ "/" ~ fmtTime(f.finalTime)));
	append(l, kv("MIN DEST FOB", fmtWt(f.minDestFob, f.minDestFob > 0)));
	append(l, kv("EXTRA/TIME", fmtWt(f.extraFuel, f.blockSet) ~ "/" ~ fmtTime(f.extraTime)));
	append(l, kv("TOW/LW", fmtWt(f.tow, f.tow > 0) ~ "/" ~ fmtWt(f.lw, f.lw > 0)));
	append(l, "");
	append(l, "ROUTE");
	foreach (var x; procLines()) append(l, x);
	append(l, "");
	foreach (var x; routeLines(0)) append(l, x);
	return l;
}

var reportToData = func {
	var f = fmgc.FMGCInternal;
	var l = [];
	var fp = activePlan();
	var dep = (fp != nil) ? safe(func { return fp.departure; }) : nil;
	var rwy = (fp != nil) ? safe(func { return fp.departure_runway; }) : nil;
	append(l, kv("DEP/RWY", (dep != nil ? dep.id : (f.toFromSet ? f.depApt : "----")) ~ "/" ~ (rwy != nil ? rwy.id : "---")));
	if (rwy != nil) {
		append(l, kv("RWY LENGTH", sprintf("%d M", math.round(rwy.length))));
		append(l, kv("RWY HDG", sprintf("%03d", math.round(rwy.heading))));
	}
	var sid = (fp != nil) ? safe(func { return fp.sid; }) : nil;
	append(l, kv("SID", sid != nil ? sid.id : "NONE"));
	append(l, "");
	append(l, kv("V1", f.v1set ? sprintf("%d", f.v1) : "---"));
	append(l, kv("VR", f.vrset ? sprintf("%d", f.vr) : "---"));
	append(l, kv("V2", f.v2set ? sprintf("%d", f.v2) : "---"));
	var ths = "";
	if (f.toFlapThsSet) {
		ths = sprintf("%s", f.toFlap) ~ (f.toThs >= 0 ? sprintf("/UP%.1f", f.toThs) : sprintf("/DN%.1f", -f.toThs));
	} else {
		ths = "-/---";
	}
	append(l, kv("FLAPS/THS", ths));
	var flexSet = getprop("/systems/fadec/limit/flex-active-cmd");
	append(l, kv("FLEX TO TEMP", flexSet ? sprintf("%d C", getprop("/systems/fadec/limit/flex-temp") or 0) : "TOGA"));
	append(l, kv("THR RED/ACC", sprintf("%d/%d", getprop("/systems/fadec/clbreduc-ft") or 0, getprop("/FMGC/internal/accel-agl-ft") or 0)));
	append(l, kv("ENG OUT ACC", getprop("/FMGC/internal/eng-out-reduc") or "---"));
	append(l, kv("TRANS ALT", sprintf("%d", f.transAlt)));
	append(l, "");
	append(l, kv("TOW (" ~ wtUnit() ~ " x1000)", fmtWt(f.tow, f.tow > 0)));
	append(l, kv("ZFWCG", f.zfwcgSet ? sprintf("%.1f", f.zfwcg) : "--.-"));
	append(l, kv("OAT", sprintf("%d C", math.round(getprop("/environment/temperature-degc") or 0))));
	append(l, kv("WIND", sprintf("%03d/%d", math.round(getprop("/environment/wind-from-heading-deg") or 0), math.round(getprop("/environment/wind-speed-kt") or 0))));
	append(l, kv("QNH", sprintf("%d", math.round(getprop("/environment/pressure-sea-level-inhg") * 33.8639))));
	return l;
}

var reportActiveFpln = func {
	var l = [];
	foreach (var x; procLines()) append(l, x);
	append(l, "");
	var from = 0;
	var fp = activePlan();
	if (fp != nil) from = math.max((safe(func { return fp.current; }) or 0) - 1, 0);
	foreach (var x; routeLines(from)) append(l, x);
	return l;
}

var latlon = func(v, pos, neg, degw) {
	var h = (v >= 0) ? pos : neg;
	v = math.abs(v);
	var d = int(v);
	var m = (v - d) * 60;
	return h ~ sprintf("%0" ~ degw ~ "d %04.1f", d, m);
}

var aidsReportNo = 0;
var reportAids = func {
	var l = [];
	aidsReportNo += 1;
	var kg = getprop("/systems/acconfig/options/weight-kgs");
	var ffUnit = kg ? "KG/H" : "LB/H";
	append(l, kv("POS", latlon(getprop("/position/latitude-deg") or 0, "N", "S", 2) ~ " " ~ latlon(getprop("/position/longitude-deg") or 0, "E", "W", 3)));
	append(l, kv("ALT (FT)", sprintf("%d", math.round(getprop("/instrumentation/altimeter/indicated-altitude-ft") or 0))));
	append(l, kv("IAS/MACH", sprintf("%d/.%02d", math.round(getprop("/velocities/airspeed-kt") or 0), math.round((getprop("/velocities/mach") or 0) * 100))));
	append(l, kv("GS/HDG", sprintf("%d/%03d", math.round(getprop("/velocities/groundspeed-kt") or 0), math.round(getprop("/orientation/heading-magnetic-deg") or 0))));
	append(l, kv("SAT/TAT", sprintf("%d/%d", math.round(getprop("/environment/temperature-degc") or 0), math.round(getprop("/systems/navigation/probes/tat-1/compute-tat") or getprop("/environment/temperature-degc") or 0))));
	append(l, kv("WIND", sprintf("%03d/%d", math.round(getprop("/environment/wind-from-heading-deg") or 0), math.round(getprop("/environment/wind-speed-kt") or 0))));
	var gw = (getprop("/fdm/jsbsim/inertia/weight-lbs") or 0) / 1000;
	append(l, kv("GW/FOB (" ~ (kg ? "T" : "KLB") ~ ")", fmtWt(gw) ~ "/" ~ fmtWt(fmgc.FMGCInternal.fob)));
	append(l, kv("FLT PHASE", sprintf("%d", getprop("/FMGC/status/phase") or 0)));
	append(l, "");
	append(l, padRight("ENG", 14) ~ padRight("1", 10) ~ "2");
	var row = func(label, prop, fmt, factor = 1) {
		var v1 = (getprop("/engines/engine[0]/" ~ prop) or 0) * factor;
		var v2 = (getprop("/engines/engine[1]/" ~ prop) or 0) * factor;
		return padRight(label, 14) ~ padRight(sprintf(fmt, v1), 10) ~ sprintf(fmt, v2);
	};
	append(l, row("N1 %", "n1-actual", "%.1f"));
	append(l, row("N2 %", "n2-actual", "%.1f"));
	append(l, row("EGT C", "egt-actual", "%d"));
	append(l, row("FF " ~ ffUnit, "ff-actual", "%d", kg ? KG_PER_LB : 1));
	append(l, row("OIL PSI", "oil-psi-actual", "%d"));
	append(l, row("OIL QT", "oil-qt-actual", "%.1f"));
	return [sprintf("AIDS REPORT <%02d> A/C STATUS", aidsReportNo), l];
}

var printAids = func {
	var r = reportAids();
	Printer.print(r[0], r[1], "AIDS");
}

var printFltLog = func(i) {
	var err = [];
	var res = call(func {
		var page = mcdu.FlightLogDatabase.getPage(1);
		var logs = mcdu.FlightLogDatabase.getLogByPage(1);
		var t = ["--.--", "--.--", "--.--", "--.--"];
		var fob = ["---.-", "---.-", "---.-", "---.-"];
		foreach (var r; logs) {
			if (r == nil) continue;
			var p = (r.state == 4) ? 3 : r.state;
			t[p] = r.time;
			fob[p] = fmtWt(r.fob);
		}
		var l = [];
		append(l, kv("FLT NUM", page.fltnum != "" ? page.fltnum : flightNumber()));
		append(l, kv("ORIG-DEST", page.tofrom != "" ? page.tofrom : "----/----"));
		append(l, "");
		append(l, padRight("", 8) ~ padRight("UTC", 12) ~ "FOB (" ~ wtUnit() ~ ")");
		var names = ["OUT", "OFF", "ON", "IN"];
		forindex (var k; names) append(l, padRight(names[k], 8) ~ padRight(t[k], 12) ~ fob[k]);
		append(l, "");
		append(l, kv("FLIGHT TIME", page.flttime));
		append(l, kv("BLOCK TIME", page.blktime));
		append(l, kv("STATE", page.fltstate != "" ? page.fltstate : "---"));
		return l;
	}, [], nil, {}, err);
	if (size(err)) {
		res = ["NO FLIGHT LOG DATA"];
	}
	mcduPrint(i, "FLT LOG", res);
}

var printSensors = func(i) {
	var oc = func(p) { return ((getprop(p) or 0) > 0.1) ? "OPEN" : "CLOSED"; };
	var l = [];
	append(l, kv("PARK BRAKE", getprop("/controls/gear/brake-parking") ? "SET" : "RELEASED"));
	append(l, kv("NOSE STRUT", getprop("/gear/gear[0]/wow") ? "GROUND" : "FLIGHT"));
	append(l, kv("L FWD DOOR", oc("/sim/model/door-positions/doorl1/position-norm")));
	append(l, kv("R FWD DOOR", oc("/sim/model/door-positions/doorr1/position-norm")));
	append(l, kv("L AFT DOOR", oc("/sim/model/door-positions/doorl4/position-norm")));
	append(l, kv("R AFT DOOR", oc("/sim/model/door-positions/doorr4/position-norm")));
	append(l, kv("GND SPEED", sprintf("%.1f", getprop("/velocities/groundspeed-kt") or 0)));
	append(l, kv("FOB (" ~ wtUnit() ~ " x1000)", fmtWt(fmgc.FMGCInternal.fob)));
	mcduPrint(i, "SENSORS", l);
}

var printAocConfig = func(i) {
	var l = [];
	append(l, kv("A/C REG", registration()));
	append(l, kv("TYPE", getprop("/MCDUC/type") or "A320"));
	append(l, kv("ATSU SW PN", "998.2459.501"));
	append(l, kv("ATSU DB PN", "998.2460.501"));
	append(l, kv("AOC ID", "AS2TOC1015010F1"));
	mcduPrint(i, "AOC CONFIGURATION", l);
}

var printAtis = func(i, idx) {
	var a = ATISInstances[idx];
	if (a == nil or a.lastATIS == nil) {
		if (i != nil) mcdu.mcdu_message(i, "NOT ALLOWED");
		return 0;
	}
	var title = "ATIS " ~ a.station ~ "/" ~ (a.type == 0 ? "ARR" : "DEP") ~ " INFO " ~ (a.receivedCode or "-") ~ " " ~ (a.receivedTime or "----") ~ "Z";
	return mcduPrint(i, title, a.lastATIS, "ATIS");
}

var printAcarsMsg = func(i, msg) {
	if (msg == nil) return 0;
	return mcduPrint(i, "ACARS MESSAGE " ~ msg.time, msg.body, "AOC");
}

# DCDU PRINT: the message shown on the DCDU
var printDcdu = func {
	var m = CPDLC.currentMsg();
	if (m == nil) return 0;
	var head = (m.kind == "telex" ? "TELEX " : (m.kind == "system" ? "ATSU " : "CPDLC ")) ~ m.time ~ (m.dir == "UP" ? " FROM " : " TO ") ~ (m.station or "");
	var body = wrap(m.text);
	if (m.response != nil) {
		append(body, "");
		append(body, "RESPONSE: " ~ m.response);
	}
	if (m.answer != nil) {
		append(body, "");
		append(body, "ANSWER:");
		foreach (var x; wrap(m.answer)) append(body, x);
	}
	if (m.status != nil and m.status != "" and m.status != "OPEN") {
		append(body, "STATUS: " ~ m.status);
	}
	return Printer.print(head, body, "DCDU");
}

# automatic print of uplinks (WX / telex), if selected on the PRINT FUNCTION page
var autoPrintUplink = func(title, body) {
	if (optAutoUplink.getBoolValue()) Printer.print(title, body, "AUTO");
}

var autoPrintAtis = func(idx) {
	if (optAutoAtis.getBoolValue()) printAtis(nil, idx);
}

# F-PLN INIT / TO DATA automatic print at first engine start
var autoPrinted = 0;
var engStartTimer = maketimer(2, func {
	var e1 = getprop("/engines/engine[0]/state") or 0;
	var e2 = getprop("/engines/engine[1]/state") or 0;
	var onGround = getprop("/gear/gear[1]/wow") or 0;
	if (e1 == 0 and e2 == 0) {
		autoPrinted = 0;
		return;
	}
	if (autoPrinted or !onGround or (e1 != 3 and e2 != 3)) return;
	autoPrinted = 1;
	if (optAutoFplnInit.getBoolValue()) Printer.print("F-PLN INIT", reportFplnInit(), "AUTO");
	if (optAutoToData.getBoolValue()) Printer.print("TO DATA", reportToData(), "AUTO");
});
setlistener("/sim/signals/fdm-initialized", func {
	# no auto print for engines already running at start (e.g. airborne start)
	var e1 = getprop("/engines/engine[0]/state") or 0;
	var e2 = getprop("/engines/engine[1]/state") or 0;
	autoPrinted = (e1 == 3 or e2 == 3);
	engStartTimer.start();
});

#############################
# Paper in the cockpit (3D) #
#############################

var Paper = {
	W: 512,
	H: 1024,
	LEN_M: 0.224,          # paper length of the 3D strip (canvas height)
	MARGIN: 20,
	LINE_H: 28,
	cv: nil,
	root: nil,
	shown: nil,
	shownCount: -1,
	init: func {
		if (me.cv != nil) return;
		me.cv = canvas.new({"name": "A320 printer paper", "size": [me.W, me.H], "view": [me.W, me.H], "mipmapping": 0});
		me.cv.setColorBackground(0.957, 0.945, 0.902, 1);
		me.cv.addPlacement({"node": "printerPaperFront"});
		me.root = me.cv.createGroup();
		# fixed text rows, only their text changes (no element churn while printing)
		me.rows = [];
		var maxLines = int((me.H - 2 * me.MARGIN) / me.LINE_H);
		for (var k = 0; k < maxLines; k += 1) {
			append(me.rows, me.root.createChild("text").setText("").setFont("LiberationFonts/LiberationMono-Regular.ttf").setFontSize(23, 1)
				.setColor(0.13, 0.13, 0.13).setAlignment("left-baseline").setTranslation(16, me.MARGIN + (k + 1) * me.LINE_H - 6));
		}
		me.shown = nil;
		me.update();
	},
	# newest printout still in the printer (not taken by the crew)
	trayPage: func {
		var n = size(Printer.pages);
		if (n == 0) return nil;
		var p = Printer.pages[n - 1];
		return p.taken ? nil : p;
	},
	update: func {
		var p = me.trayPage();
		if (p == nil) {
			printerPaperOut.setDoubleValue(0);
			me.shown = nil;
			return;
		}
		var count = p.done ? size(p.lines) : p.printed;
		var mPerPx = me.LEN_M / me.H;
		printerPaperOut.setDoubleValue(math.min((me.MARGIN + count * me.LINE_H + 10) * mPerPx, me.LEN_M));
		if (me.cv == nil or (me.shown == p and me.shownCount == count)) return;
		me.shown = p;
		me.shownCount = count;
		var maxLines = size(me.rows);
		var first = math.max(count - maxLines, 0); # long printouts: the start has folded over
		forindex (var r; me.rows) {
			var k = first + r;
			me.rows[r].setText((k < count) ? p.lines[k] : "");
		}
	},
};
setlistener("/sim/signals/fdm-initialized", func {
	settimer(func { Paper.init(); }, 3);
});

##################
# Paper window   #
##################

var PrinterDialog = {
	W: 420,
	H: 700,
	TOP: 92,        # toolbar height
	LINE_H: 19,
	win: nil,
	cv: nil,
	root: nil,
	paper: nil,
	idx: -1,        # shown printout (index into Printer.pages)
	scroll: 0,
	follow: 1,      # keep the newest line visible while printing
	buttons: [],
	isOpen: func { return me.win != nil; },
	toggle: func {
		if (me.win != nil) me.close(); else me.open(0);
	},
	open: func(fromPrint = 0) {
		if (me.win != nil) {
			me.redraw();
			return;
		}
		me.win = canvas.Window.new([me.W, me.H], "dialog").set("title", "A320 Drucker");
		me.win.del = func() {
			PrinterDialog.win = nil;
			PrinterDialog.cv = nil;
			call(canvas.Window.del, [], me);
		};
		me.cv = me.win.createCanvas().set("background", "#2b2e33");
		me.root = me.cv.createGroup();
		me.cv.addEventListener("click", func(e) { PrinterDialog._click(e); });
		me.cv.addEventListener("wheel", func(e) { PrinterDialog._wheel(e); });
		me.cv.addEventListener("drag", func(e) { PrinterDialog._drag(e); });
		me.idx = size(Printer.pages) - 1;
		me.scroll = 0;
		me.follow = 1;
		me.redraw();
	},
	close: func {
		if (me.win != nil) me.win.del();
	},
	# click on the paper in the cockpit: tear it off and look at it
	takePaper: func {
		var p = Paper.trayPage();
		if (p == nil) return;
		if (p.done) {
			foreach (var x; Printer.pages) if (x.done) x.taken = 1;
			Paper.update();
		}
		me.open(0);
		forindex (var k; Printer.pages) if (Printer.pages[k] == p) me.idx = k;
		me.scroll = 0;
		me.follow = 1;
		me.redraw();
	},
	showLatest: func {
		me.idx = size(Printer.pages) - 1;
		me.scroll = 0;
		me.follow = 1;
		me.redraw();
	},
	_btn: func(x, y, w, h, label, action, enabled = 1) {
		var g = me.root.createChild("group");
		g.createChild("path").rect(x, y, w, h, {"border-radius": 4})
			.setColorFill(enabled ? "#4a5058" : "#363a40").setColor("#6b737d").setStrokeLineWidth(1);
		g.createChild("text").setText(label).setFont("LiberationFonts/LiberationSans-Bold.ttf").setFontSize(13)
			.setColor(enabled ? "#f0f0f0" : "#80868e").setAlignment("center-center").setTranslation(x + w / 2, y + h / 2 + 1);
		if (enabled) append(me.buttons, {x: x, y: y, w: w, h: h, f: action});
	},
	redraw: func {
		if (me.win == nil) return;
		me.root.removeAllChildren();
		me.buttons = [];
		var n = size(Printer.pages);
		if (me.idx >= n) me.idx = n - 1;
		if (me.idx < 0 and n > 0) me.idx = n - 1;

		# toolbar
		me._btn(10, 10, 92, 28, "< Älter", func { PrinterDialog._go(-1); }, me.idx > 0);
		me._btn(108, 10, 92, 28, "Neuer >", func { PrinterDialog._go(1); }, me.idx >= 0 and me.idx < n - 1);
		me._btn(206, 10, 98, 28, "Abreißen", func { PrinterDialog._tear(); }, me.idx >= 0 and Printer.pages[me.idx].done);
		me._btn(310, 10, 100, 28, "Alle weg", func { Printer.clear(); PrinterDialog.showLatest(); }, n > 0);
		me._btn(10, 46, 200, 24, "Auto-Öffnen: " ~ (optPopup.getBoolValue() ? "AN" : "AUS"),
			func { optPopup.setBoolValue(!optPopup.getBoolValue()); saveOptions(); PrinterDialog.redraw(); });
		var status = "";
		if (!Printer.powered()) status = "KEIN STROM (AC BUS 1)";
		elsif (printerPrinting.getBoolValue()) status = "DRUCKT ...";
		elsif (n == 0) status = "KEIN AUSDRUCK";
		else status = sprintf("AUSDRUCK %d/%d", me.idx + 1, n);
		me.root.createChild("text").setText(status).setFont("LiberationFonts/LiberationSans-Bold.ttf").setFontSize(13)
			.setColor(printerPrinting.getBoolValue() ? "#ffcc55" : "#c8ccd2").setAlignment("right-center").setTranslation(me.W - 12, 58);
		if (n > 0) {
			me.root.createChild("text").setText(Printer.pages[me.idx].title).setFont("LiberationFonts/LiberationSans-Regular.ttf").setFontSize(12)
				.setColor("#9aa0a8").setAlignment("left-center").setTranslation(12, 82).setMaxWidth(me.W - 24);
		}

		# paper (clipped below the toolbar)
		var pg = me.root.createChild("group");
		pg.set("clip", "rect(" ~ me.TOP ~ "px, " ~ me.W ~ "px, " ~ me.H ~ "px, 0px)");
		if (n == 0) {
			pg.createChild("text").setText("Der Drucker hat noch nichts gedruckt.\n\nDrucken: MCDU (ATIS, ACARS-Nachrichten,\nFLT LOG, DATA > PRINT FUNCTION ...),\nDCDU-Taste PRINT, Pedestal-Taste AIDS PRINT.")
				.setFont("LiberationFonts/LiberationSans-Regular.ttf").setFontSize(13).setColor("#c8ccd2")
				.setAlignment("left-top").setTranslation(24, me.TOP + 30);
			return;
		}
		var p = Printer.pages[me.idx];
		var shown = p.done ? size(p.lines) : p.printed;
		var paperH = 26 + shown * me.LINE_H + 22;
		var viewH = me.H - me.TOP - 10;
		var maxScroll = math.max(paperH - viewH, 0);
		if (!p.done and me.follow) me.scroll = maxScroll; # paper comes out of the printer
		me.scroll = math.clamp(me.scroll, 0, maxScroll);
		var x0 = 22;
		var pw = me.W - 44;
		var y0 = me.TOP + 6 - me.scroll;
		# shadow + paper
		pg.createChild("path").rect(x0 + 3, y0 + 3, pw, paperH).setColorFill("#1a1c1f");
		pg.createChild("path").rect(x0, y0, pw, paperH).setColorFill("#f4f1e6");
		# torn bottom edge
		if (p.done) {
			var edge = pg.createChild("path").moveTo(x0, y0 + paperH);
			var k = 0;
			for (var x = x0; x < x0 + pw; x += 8) {
				k += 1;
				edge.lineTo(x + 4, y0 + paperH + (math.mod(k, 2) ? 5 : 1));
			}
			edge.lineTo(x0 + pw, y0 + paperH).close().setColorFill("#f4f1e6");
		}
		var tg = pg.createChild("group");
		for (var k = 0; k < shown; k += 1) {
			var y = y0 + 22 + k * me.LINE_H;
			if (y < me.TOP - me.LINE_H or y > me.H + me.LINE_H) continue;
			tg.createChild("text").setText(p.lines[k]).setFont("LiberationFonts/LiberationMono-Regular.ttf").setFontSize(15)
				.setColor("#202020").setAlignment("left-baseline").setTranslation(x0 + 14, y + 12);
		}
		# scroll bar
		if (maxScroll > 0) {
			var trackH = viewH;
			var barH = math.max(trackH * viewH / paperH, 24);
			var barY = me.TOP + 6 + (trackH - barH) * (me.scroll / maxScroll);
			me.root.createChild("path").rect(me.W - 10, barY, 5, barH, {"border-radius": 2}).setColorFill("#7d858f");
		}
	},
	_go: func(d) {
		me.idx = math.clamp(me.idx + d, 0, size(Printer.pages) - 1);
		me.scroll = 0;
		me.follow = 0;
		me.redraw();
	},
	_tear: func {
		Printer.remove(me.idx);
		if (me.idx >= size(Printer.pages)) me.idx = size(Printer.pages) - 1;
		me.scroll = 0;
		me.redraw();
	},
	_pos: func(e) {
		var x = e.localX;
		var y = e.localY;
		if (x == nil) x = e.clientX;
		if (y == nil) y = e.clientY;
		return [x, y];
	},
	_click: func(e) {
		var p = me._pos(e);
		foreach (var b; me.buttons) {
			if (p[0] >= b.x and p[0] <= b.x + b.w and p[1] >= b.y and p[1] <= b.y + b.h) {
				b.f();
				return;
			}
		}
	},
	_wheel: func(e) {
		me.follow = 0;
		me.scroll -= e.deltaY * 3 * me.LINE_H;
		me.redraw();
	},
	_drag: func(e) {
		me.follow = 0;
		me.scroll -= e.deltaY;
		me.redraw();
	},
};

# keep the status line (power / printing) up to date while the window is open
var dialogTimer = maketimer(1, func {
	if (PrinterDialog.win != nil and !printerPrinting.getBoolValue()) PrinterDialog.redraw();
});
dialogTimer.start();

####################################
# MCDU: PRINT FUNCTION page + keys #
####################################

var PrinterPages = {
	goPage: func(i, p) {
		setprop("/MCDU[" ~ i ~ "]/page", p);
		canvas_mcdu.pageSwitch[i].setBoolValue(0);
	},
	toggle: func(i, node) {
		node.setBoolValue(!node.getBoolValue());
		saveOptions();
		canvas_mcdu.pageSwitch[i].setBoolValue(0);
	},
	ownsPage: func(page) {
		return page == "PRINTFUNC";
	},
	# called first in lskbutton/rskbutton; returns 1 when the key was used
	handleKey: func(i, side, btn) {
		var page = getprop("/MCDU[" ~ i ~ "]/page");
		var key = side ~ num(btn);
		if (page == "PRINTFUNC") {
			if (key == "L1") me.toggle(i, optAutoFplnInit);
			elsif (key == "L2") me.toggle(i, optAutoToData);
			elsif (key == "L3") me.toggle(i, optAutoAtis);
			elsif (key == "L4") me.toggle(i, optAutoUplink);
			elsif (key == "R1") mcduPrint(i, "F-PLN INIT", reportFplnInit());
			elsif (key == "R2") mcduPrint(i, "TO DATA", reportToData());
			elsif (key == "R3") mcduPrint(i, "ACTIVE F-PLN", reportActiveFpln());
			elsif (key == "R4") { var r = reportAids(); mcduPrint(i, r[0], r[1]); }
			elsif (key == "L6") me.goPage(i, "DATA");
			else mcdu.mcdu_message(i, "NOT ALLOWED");
			return 1;
		}
		if (page == "DATA" and key == "R5") { me.goPage(i, "PRINTFUNC"); return 1; }
		if (page == "FLTLOG" and key == "L5") { printFltLog(i); return 1; }
		if (page == "SENSORS" and key == "L5") { printSensors(i); return 1; }
		if (page == "AOCCONFIG" and key == "R6") { printAocConfig(i); return 1; }
		if (page == "ATISDETAIL" and key == "R6") {
			var a = canvas_mcdu.myAtis[i];
			if (a != nil) printAtis(i, a.index);
			return 1;
		}
		if (page == "ATIS" and key == "R6") { me.toggle(i, optAutoAtis); return 1; }
		if (page == "RECEIVEDMSG" and key == "R6") {
			var p = canvas_mcdu.myReceivedMessage[i];
			var db = mcdu.ReceivedMessagesDatabase;
			if (p != nil and p.curPage >= 1 and p.curPage <= db.getSize()) printAcarsMsg(i, db.database.vector[p.curPage - 1]);
			else mcdu.mcdu_message(i, "NOT ALLOWED");
			return 1;
		}
		return 0;
	},
	# called every frame at the end of the MCDU page update: PRINT labels on existing pages
	overlay: func(obj, i, page) {
		if (page == "ATIS") {
			var auto = optAutoAtis.getBoolValue();
			obj["Simple_R6S"].setText(auto ? "PRINT AUTO " : "PRINT MANUAL ");
			obj["Simple_R6"].setText(auto ? "SET MANUAL*" : "SET AUTO*");
		} elsif (page == "RECEIVEDMSG") {
			obj["Simple_R6"].setText("PRINT*");
			obj["Simple_R6"].setColor(canvas_mcdu.BLUE);
			obj["Simple_R6"].show();
		} elsif (page == "FLTLOG" or page == "SENSORS") {
			obj["Simple_L5"].setText("*PRINT");
		} elsif (page == "AOCCONFIG") {
			obj["Simple_R6"].setText("PRINT*");
		} elsif (page == "ATISDETAIL") {
			obj["Simple_R6"].setText("PRINT*");
			obj["Simple_R6_Arrow"].hide();
		}
	},
	renderPage: func(obj, i, page) {
		if (canvas_mcdu.pageSwitch[i].getBoolValue()) return;
		obj.defaultHideWithCenter();
		obj.defaultPageNumbers();
		obj["arrowsDepArr"].hide();
		obj["Simple_L0S"].hide();
		obj["Simple_C3B"].hide();
		obj["Simple_C4B"].hide();
		canvas_mcdu.showLeft(obj, 1, 1, 1, 1, -1, 1);
		canvas_mcdu.showLeftS(obj, 1, 1, 1, 1, -1, -1);
		canvas_mcdu.showLeftArrow(obj, -1, -1, -1, -1, -1, 1);
		canvas_mcdu.showRight(obj, 1, 1, 1, 1, -1, -1);
		canvas_mcdu.showRightS(obj, 1, 1, 1, 1, -1, -1);
		canvas_mcdu.showRightArrow(obj, -1, -1, -1, -1, -1, -1);
		canvas_mcdu.showCenter(obj, -1, -1, -1, -1, 1, -1);
		canvas_mcdu.showCenterS(obj, -1, -1, -1, -1, -1, -1);
		obj.standardFontSize();
		obj.colorLeft("blu", "blu", "blu", "blu", "wht", "wht");
		obj.colorLeftS("wht", "wht", "wht", "wht", "wht", "wht");
		obj.colorRight("blu", "blu", "blu", "blu", "wht", "wht");
		obj.colorRightS("wht", "wht", "wht", "wht", "wht", "wht");
		obj.colorCenter("wht", "wht", "wht", "wht", "grn", "wht");
		obj["Simple_Title"].setText("PRINT FUNCTION");
		obj["Simple_Title"].setColor(canvas_mcdu.WHITE);
		var yn = func(n) { return n.getBoolValue() ? "*AUTO" : "*MANUAL"; };
		obj["Simple_L1S"].setText(" F-PLN INIT");
		obj["Simple_L1"].setText(yn(optAutoFplnInit));
		obj["Simple_L2S"].setText(" TO DATA");
		obj["Simple_L2"].setText(yn(optAutoToData));
		obj["Simple_L3S"].setText(" ATIS");
		obj["Simple_L3"].setText(yn(optAutoAtis));
		obj["Simple_L4S"].setText(" WX/TELEX UPLINK");
		obj["Simple_L4"].setText(yn(optAutoUplink));
		obj["Simple_R1S"].setText("F-PLN INIT ");
		obj["Simple_R1"].setText("PRINT*");
		obj["Simple_R2S"].setText("TO DATA ");
		obj["Simple_R2"].setText("PRINT*");
		obj["Simple_R3S"].setText("ACTIVE F-PLN ");
		obj["Simple_R3"].setText("PRINT*");
		obj["Simple_R4S"].setText("AIDS REPORT ");
		obj["Simple_R4"].setText("PRINT*");
		obj["Simple_C5"].setFontSize(canvas_mcdu.small);
		obj["Simple_C5"].setText("INIT/TO AUTO:ENG START");
		obj["Simple_L6"].setText(" RETURN");
		canvas_mcdu.pageSwitch[i].setBoolValue(1);
	},
};
