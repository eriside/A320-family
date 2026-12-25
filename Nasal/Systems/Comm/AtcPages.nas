# A3XX MCDU ATC COMM pages for Hoppie CPDLC (custom)
# Makes the existing ATC pages work: NOTIFICATION, CONNECTION STATUS, LAT REQ, VERT REQ 1/2,
# WHEN CAN WE EXPECT, OTHER REQ, TEXT 1/2 (free text), plus new DEPART REQ (PDC) and MSG RECORD pages.
# Request pages: enter values, REQ DISPL puts the request on the DCDU, SEND on the DCDU transmits it.

var reqPages = ["LATREQ", "VERTREQ1", "VERTREQ2", "WHENCAN", "OTHERREQ", "MCDUTEXT", "MCDUTEXT2"];
var ownPages = ["DEPARTREQ", "MSGRECORD"];

# ---- input formats ----
var fmtAlt = func(s) {
	s = string.uc(s);
	if (left(s, 2) == "FL") s = substr(s, 2);
	var n = num(s);
	if (n == nil or n != int(n) or n <= 0) return nil;
	if (n < 1000) {
		if (n > 600) return nil;
		return sprintf("FL%03d", n);
	}
	if (n > 45000) return nil;
	return n ~ " FT";
};
var fmtSpd = func(s) {
	s = string.uc(s);
	var mach = 0;
	if (left(s, 1) == "M") { s = substr(s, 1); mach = 1; }
	if (mach and size(s) == 2 and num(s) != nil) s = "." ~ s; # M78 = M.78
	if (left(s, 1) == ".") {
		var m = num("0" ~ s);
		if (m == nil or m < 0.3 or m > 0.95) return nil;
		return sprintf("M.%02d", math.round(m * 100));
	}
	var n = num(s);
	if (n == nil) return nil;
	if (n < 1 and n >= 0.3) return sprintf("M.%02d", math.round(n * 100));
	if (n != int(n) or n < 100 or n > 400) return nil;
	return n ~ " KT";
};
var fmtDeg = func(s) {
	var n = num(s);
	if (n == nil or n != int(n) or n < 0 or n > 360) return nil;
	return sprintf("%03d", n == 360 ? 360 : n);
};
var fmtIdent = func(s) {
	s = string.uc(s);
	if (size(s) < 2 or size(s) > 7) return nil;
	for (var k = 0; k < size(s); k += 1) {
		var c = s[k];
		if (!((c >= 48 and c <= 57) or (c >= 65 and c <= 90))) return nil;
	}
	return s;
};
var fmtFreq = func(s) {
	var n = num(s);
	if (n == nil or n < 118 or n > 137) return nil;
	return sprintf("%.3f", n);
};
# "L10", "10L", "R5", "5R", "10" (either side) -> [nm, side text]
var fmtSide = func(s) {
	s = string.uc(s);
	var side = "";
	if (left(s, 1) == "L" or left(s, 1) == "R") { side = left(s, 1); s = substr(s, 1); }
	elsif (right(s, 1) == "L" or right(s, 1) == "R") { side = right(s, 1); s = left(s, size(s) - 1); }
	var n = num(s);
	if (n == nil or n <= 0 or n > 99) return nil;
	return {nm: n, side: side, disp: side ~ n};
};
var splitSlash = func(s) {
	var p = find("/", s);
	if (p < 0) return [s, ""];
	return [substr(s, 0, p), substr(s, p + 1)];
};

var AtcReq = {
	data: [{}, {}],
	freeText: [["", "", "", "", ""], ["", "", "", "", ""]],
	departData: [{}, {}],
	# page -> button -> field definition
	#   type: alt, spd, deg, ident, freq, side, alt2 (a/b), spd2 (a/b), altAt (alt[/pos]), toggle, optfreq
	fields: {
		VERTREQ1: {
			L1: {key: "climb", type: "altAt", ph: "[    ]/[     ]"},
			L2: {key: "descend", type: "altAt", ph: "[    ]/[     ]"},
			L3: {key: "wcweHigher", type: "toggle", label: " HIGHER ALT"},
			R1: {key: "level", type: "alt", ph: "[   ]"},
			R2: {key: "speed", type: "spd", ph: "[   ]"},
			R3: {key: "wcweLower", type: "toggle", label: "LOWER ALT "},
			R4: {key: "wcweSpd", type: "spd", ph: "[    ]"},
		},
		VERTREQ2: {
			L1: {key: "block", type: "alt2", ph: "[    ]/[     ]"},
			L2: {key: "crzClb", type: "alt", ph: "[    ]"},
			L3: {key: "wcweHigher", type: "toggle", label: " HIGHER ALT"},
			L4: {key: "wcweCrzClb", type: "alt", ph: "[    ]"},
			R1: {key: "vmcDes", type: "toggle", label: "DESCENT "},
			R2: {key: "spdRange", type: "spd2", ph: "[   ]/[   ]"},
			R3: {key: "wcweLower", type: "toggle", label: "LOWER ALT "},
			R4: {key: "wcweSpdRange", type: "spd2", ph: "[   ]/[   ]"},
		},
		LATREQ: {
			L1: {key: "dirTo", type: "ident", ph: "[    ]"},
			L2: {key: "sid", type: "ident", ph: "[   ]"},
			L3: {key: "heading", type: "deg", ph: "[  ]°"},
			R1: {key: "wxDev", type: "side", ph: "[  ]"},
			R2: {key: "offset", type: "side", ph: "[  ]/[    ]"},
			R3: {key: "gndTrk", type: "deg", ph: "[  ]°"},
			R4: {key: "backOnRoute", type: "toggle", label: "BACK ON ROUTE "},
		},
		WHENCAN: {
			L1: {key: "wcweHigher", type: "toggle", label: " HIGHER ALT"},
			L2: {key: "wcweCrzClb", type: "alt", ph: "[    ]"},
			R1: {key: "wcweLower", type: "toggle", label: "LOWER ALT "},
			R2: {key: "wcweSpd", type: "spd", ph: "[  ]"},
			R3: {key: "wcweSpdRange", type: "spd2", ph: "[  ]/[  ]"},
			R4: {key: "backOnRoute", type: "toggle", label: "BACK ON ROUTE "},
		},
		OTHERREQ: {
			L1: {key: "voice", type: "optfreq", ph: " CONTACT----[       ]"},
			L2: {key: "ownSep", type: "toggle", label: " OWN SEPARATION & VMC"},
			L3: {key: "clearance", type: "toggle", label: " CLEARANCE"},
		},
	},
	# order and wording of the request elements (ICAO Doc 4444 / FANS)
	compose: func(i, page) {
		var d = me.data[i];
		var el = [];
		var keys = [];
		foreach (var b; ["L1", "L2", "L3", "L4", "R1", "R2", "R3", "R4"]) {
			if (contains(me.fields[page], b)) append(keys, me.fields[page][b].key);
		}
		var has = func(k) { return contains(d, k) and d[k] != nil and vecindex(keys, k) != nil; };
		if (has("climb")) append(el, (d.climb[1] != "" ? "AT " ~ d.climb[1] ~ " " : "") ~ "REQUEST CLIMB TO " ~ d.climb[0]);
		if (has("descend")) append(el, (d.descend[1] != "" ? "AT " ~ d.descend[1] ~ " " : "") ~ "REQUEST DESCENT TO " ~ d.descend[0]);
		if (has("level")) append(el, "REQUEST " ~ d.level);
		if (has("block")) append(el, "REQUEST BLOCK " ~ d.block[0] ~ " TO " ~ d.block[1]);
		if (has("crzClb")) append(el, "REQUEST CRUISE CLIMB TO " ~ d.crzClb);
		if (has("vmcDes")) append(el, "REQUEST VMC DESCENT");
		if (has("speed")) append(el, "REQUEST " ~ d.speed);
		if (has("spdRange")) append(el, "REQUEST " ~ d.spdRange[0] ~ " TO " ~ d.spdRange[1]);
		if (has("dirTo")) append(el, "REQUEST DIRECT TO " ~ d.dirTo);
		if (has("sid")) append(el, "REQUEST " ~ d.sid ~ " DEPARTURE");
		if (has("heading")) append(el, "REQUEST HEADING " ~ d.heading);
		if (has("gndTrk")) append(el, "REQUEST GROUND TRACK " ~ d.gndTrk);
		if (has("wxDev")) append(el, "REQUEST WEATHER DEVIATION UP TO " ~ d.wxDev.nm ~ " NM " ~ me.sideText(d.wxDev.side) ~ " OF ROUTE");
		if (has("offset")) append(el, (d.offset.at != "" ? "AT " ~ d.offset.at ~ " " : "") ~ "REQUEST OFFSET " ~ d.offset.nm ~ " NM " ~ me.sideText(d.offset.side) ~ " OF ROUTE");
		if (has("voice")) append(el, "REQUEST VOICE CONTACT" ~ (d.voice != "" ? " " ~ d.voice : ""));
		if (has("ownSep")) append(el, "REQUEST OWN SEPARATION AND VMC");
		if (has("clearance")) append(el, "REQUEST CLEARANCE");
		if (has("wcweHigher")) append(el, "WHEN CAN WE EXPECT HIGHER ALTITUDE");
		if (has("wcweLower")) append(el, "WHEN CAN WE EXPECT LOWER ALTITUDE");
		if (has("wcweCrzClb")) append(el, "WHEN CAN WE EXPECT CRUISE CLIMB TO " ~ d.wcweCrzClb);
		if (has("wcweSpd")) append(el, "WHEN CAN WE EXPECT " ~ d.wcweSpd);
		if (has("wcweSpdRange")) append(el, "WHEN CAN WE EXPECT " ~ d.wcweSpdRange[0] ~ " TO " ~ d.wcweSpdRange[1]);
		if (has("backOnRoute")) append(el, "WHEN CAN WE EXPECT BACK ON ROUTE");
		return el;
	},
	sideText: func(s) {
		return (s == "L") ? "LEFT" : ((s == "R") ? "RIGHT" : "EITHER SIDE");
	},
	textElements: func(i) {
		var el = [];
		var reason = freeTexts[i].getText();
		if (reason != "") append(el, reason);
		var ft = "";
		foreach (var t; me.freeText[i]) {
			if (t != "") ft ~= (ft == "" ? "" : " ") ~ t;
		}
		if (ft != "") append(el, ft);
		return el;
	},
	clearText: func(i) {
		me.freeText[i] = ["", "", "", "", ""];
		freeTexts[i].selection = 9;
		freeTexts[i].changed = 1;
	},
	erase: func(i, page) {
		foreach (var b; keys(me.fields[page])) {
			var k = me.fields[page][b].key;
			if (contains(me.data[i], k)) delete(me.data[i], k);
		}
	},
	msg: func(i, text) {
		mcdu.mcdu_message(i, text);
	},
	goPage: func(i, page) {
		setprop("/MCDU[" ~ i ~ "]/page", page);
		canvas_mcdu.pageSwitch[i].setBoolValue(0);
	},
	display: func(i, elements, ra) {
		if (size(elements) == 0) {
			me.msg(i, "NOT ALLOWED");
			return 0;
		}
		var text = "";
		foreach (var e; elements) text ~= (text == "" ? "" : " ") ~ e;
		CPDLC.draft(text, ra);
		return 1;
	},
	# ---- keys ----
	handleKey: func(i, side, btn) {
		var page = getprop("/MCDU[" ~ i ~ "]/page");
		btn = num(btn);
		var key = side ~ btn;
		var sp = mcdu_scratchpad.scratchpads[i].scratchpad;
		if (page == "ATCMENU" and key == "L4") { me.goPage(i, "MSGRECORD"); return 1; }
		if (page == "ATCMENU2" and key == "L1") { me.goPage(i, "DEPARTREQ"); return 1; }
		if (page == "NOTIFICATION" and key == "R2") {
			if (notificationSystem.notifyAirport == nil) { me.msg(i, "NOT ALLOWED"); return 1; }
			var err = CPDLC.logon(string.uc(notificationSystem.notifyAirport));
			if (err != nil) me.msg(i, err);
			canvas_mcdu.pageSwitch[i].setBoolValue(0);
			return 1;
		}
		if (page == "NOTIFICATION" and key == "L2") {
			if (sp == "CLR") {
				notificationSystem.notifyAirport = nil;
				notificationSystem.hasNotified = 0;
				mcdu_scratchpad.scratchpads[i].empty();
				return 1;
			}
			var id = fmtIdent(sp);
			if (id == nil or size(id) < 3) { me.msg(i, "FORMAT ERROR"); return 1; }
			notificationSystem.notifyAirport = id;
			notificationSystem.hasNotified = 0;
			mcdu_scratchpad.scratchpads[i].empty();
			canvas_mcdu.pageSwitch[i].setBoolValue(0);
			return 1;
		}
		if (page == "CONNECTSTATUS" and key == "R1") {
			if (CPDLC.status() >= 1) CPDLC.logoff();
			else me.msg(i, "NOT ALLOWED");
			return 1;
		}
		if (page == "DEPARTREQ") return me.departKey(i, key, sp);
		if (page == "MSGRECORD") {
			if (key == "L6") { me.goPage(i, "ATCMENU"); return 1; }
			if (key == "R6") { CPDLC.record = []; canvas_mcdu.pageSwitch[i].setBoolValue(0); return 1; }
			return 1;
		}
		if (page == "MCDUTEXT" or page == "MCDUTEXT2") {
			var line = -1;
			if (page == "MCDUTEXT" and key == "L4") line = 0;
			if (page == "MCDUTEXT2" and side == "L" and btn >= 1 and btn <= 4) line = btn;
			if (line >= 0) {
				if (sp == "CLR") {
					me.freeText[i][line] = "";
				} elsif (size(sp) > 0) {
					me.freeText[i][line] = string.uc(sp);
				} else {
					me.msg(i, "NOT ALLOWED");
					return 1;
				}
				mcdu_scratchpad.scratchpads[i].empty();
				canvas_mcdu.pageSwitch[i].setBoolValue(0);
				return 1;
			}
			if (key == "L5") { me.clearText(i); canvas_mcdu.pageSwitch[i].setBoolValue(0); return 1; }
			if (key == "R6") {
				# text alone (or reason + text) as free text message; pending requests of other pages are not included
				if (me.display(i, me.textElements(i), "N")) {
					me.clearText(i);
					me.goPage(i, "ATCMENU");
				}
				return 1;
			}
			return 0; # reason prefixes: original handlers
		}
		if (!contains(me.fields, page)) return 0;
		if (key == "L5") { me.erase(i, page); me.clearText(i); canvas_mcdu.pageSwitch[i].setBoolValue(0); return 1; }
		if (key == "R5") { me.returnPage = page; me.goPage(i, "MCDUTEXT"); return 1; }
		if (key == "R6") {
			var el = me.compose(i, page);
			if (size(el) == 0) { me.msg(i, "NOT ALLOWED"); return 1; }
			foreach (var t; me.textElements(i)) append(el, t);
			if (me.display(i, el, "Y")) {
				me.erase(i, page);
				me.clearText(i);
				me.goPage(i, "ATCMENU");
			}
			return 1;
		}
		if (!contains(me.fields[page], key)) return 0;
		var f = me.fields[page][key];
		me.input(i, f, sp);
		canvas_mcdu.pageSwitch[i].setBoolValue(0);
		return 1;
	},
	input: func(i, f, sp) {
		var d = me.data[i];
		var k = f.key;
		if (sp == "CLR") {
			if (contains(d, k)) delete(d, k);
			mcdu_scratchpad.scratchpads[i].empty();
			return;
		}
		if (f.type == "toggle") {
			if (sp != "") { me.msg(i, "NOT ALLOWED"); return; }
			if (contains(d, k)) delete(d, k); else d[k] = 1;
			return;
		}
		if (f.type == "optfreq" and sp == "") {
			if (contains(d, k)) delete(d, k); else d[k] = "";
			return;
		}
		if (sp == "") { me.msg(i, "NOT ALLOWED"); return; }
		var v = nil;
		if (f.type == "alt") v = fmtAlt(sp);
		elsif (f.type == "spd") v = fmtSpd(sp);
		elsif (f.type == "deg") v = fmtDeg(sp);
		elsif (f.type == "ident") v = fmtIdent(sp);
		elsif (f.type == "optfreq") v = fmtFreq(sp);
		elsif (f.type == "altAt") {
			var p = splitSlash(sp);
			var a = fmtAlt(p[0]);
			var at = (p[1] == "") ? "" : fmtIdent(p[1]);
			if (a != nil and at != nil) v = [a, at];
		} elsif (f.type == "alt2" or f.type == "spd2") {
			var p = splitSlash(sp);
			var fn = (f.type == "alt2") ? fmtAlt : fmtSpd;
			var a = fn(p[0]);
			var b = fn(p[1]);
			if (a != nil and b != nil) v = [a, b];
		} elsif (f.type == "side") {
			var p = splitSlash(sp);
			v = fmtSide(p[0]);
			if (v != nil) {
				v.at = (p[1] == "") ? "" : fmtIdent(p[1]);
				if (v.at == nil) v = nil;
			}
		}
		if (v == nil) { me.msg(i, "FORMAT ERROR"); return; }
		d[k] = v;
		mcdu_scratchpad.scratchpads[i].empty();
	},
	valueText: func(f, v) {
		if (f.type == "toggle") return f.label;
		if (f.type == "altAt") return v[0] ~ (v[1] != "" ? "/" ~ v[1] : "");
		if (f.type == "alt2" or f.type == "spd2") return v[0] ~ "/" ~ v[1];
		if (f.type == "side") return v.disp ~ (v.at != "" ? "/" ~ v.at : "");
		if (f.type == "optfreq") return " CONTACT----" ~ (v == "" ? "[       ]" : v);
		if (f.type == "deg") return v ~ "°";
		return v;
	},
	# ---- drawing: called every frame at the end of the MCDU page update ----
	overlay: func(obj, i, page) {
		if (page == "NOTIFICATION") {
			if (fmgc.FMGCInternal.flightNumSet and Hoppie.logonCode() == "") {
				obj["Simple_C5"].setText("NO HOPPIE LOGON CODE");
				obj["Simple_C5"].show();
			}
			return;
		}
		if (page == "MCDUTEXT" or page == "MCDUTEXT2") {
			if (page == "MCDUTEXT") {
				var t = me.freeText[i][0];
				obj["Simple_L4"].setText(t == "" ? "[                      ]" : t);
			} else {
				for (var k = 1; k <= 4; k += 1) {
					var t = me.freeText[i][k];
					obj["Simple_L" ~ k].setText(t == "" ? "[                      ]" : t);
				}
			}
			return;
		}
		if (!contains(me.fields, page)) return;
		var d = me.data[i];
		foreach (var b; keys(me.fields[page])) {
			var f = me.fields[page][b];
			var el = obj["Simple_" ~ b];
			if (contains(d, f.key)) {
				el.setText(me.valueText(f, d[f.key]));
				el.setColor(canvas_mcdu.BLUE);
				if (f.type == "toggle") obj["Simple_" ~ b ~ "_Arrow"].hide();
			} else {
				if (f.type == "toggle") {
					el.setText(f.label);
					el.setColor(canvas_mcdu.WHITE);
				} elsif (f.type == "optfreq") {
					el.setText(f.ph);
				} else {
					el.setText(f.ph);
					el.setColor(canvas_mcdu.BLUE);
				}
			}
		}
	},
	ownsPage: func(page) {
		return vecindex(ownPages, page) != nil;
	},
	# ---- new pages ----
	acType: func() {
		var a = string.uc(getprop("/sim/aircraft") or "");
		if (find("A321NEO", a) >= 0) return "A21N";
		if (find("A321", a) >= 0) return "A321";
		if (find("A319", a) >= 0) return "A319";
		if (find("NEO", a) >= 0) return "A20N";
		return "A320";
	},
	departKey: func(i, key, sp) {
		var d = me.departData[i];
		if (key == "L6") { me.goPage(i, "ATCMENU2"); return 1; }
		var set = func(k, v) {
			if (sp == "CLR") { if (contains(d, k)) delete(d, k); }
			elsif (v == nil) { me.msg(i, "FORMAT ERROR"); return; }
			else d[k] = v;
			mcdu_scratchpad.scratchpads[i].empty();
			canvas_mcdu.pageSwitch[i].setBoolValue(0);
		};
		if (key == "L2") { set("stand", (size(sp) >= 1 and size(sp) <= 5) ? string.uc(sp) : nil); return 1; }
		if (key == "R2") { set("atis", (size(sp) == 1 and string.uc(sp)[0] >= 65 and string.uc(sp)[0] <= 90) ? string.uc(sp) : nil); return 1; }
		if (key == "L3") { set("type", fmtIdent(sp)); return 1; }
		if (key == "R3") { set("station", fmtIdent(sp)); return 1; }
		if (key == "L4") { set("text", size(sp) > 0 ? string.uc(sp) : nil); return 1; }
		if (key == "R6") {
			var cs = Hoppie.callsign();
			var dep = fmgc.FMGCInternal.depApt;
			var arr = fmgc.FMGCInternal.arrApt;
			if (cs == "" or dep == "" or arr == "" or !contains(d, "atis")) { me.msg(i, "NOT ALLOWED"); return 1; }
			var stand = contains(d, "stand") ? d.stand : "";
			var text = "REQUEST PREDEP CLEARANCE " ~ cs ~ " " ~ (contains(d, "type") ? d.type : me.acType()) ~ " TO " ~ arr ~ " AT " ~ dep ~ (stand != "" ? " STAND " ~ stand : "") ~ " ATIS " ~ d.atis;
			if (contains(d, "text")) text ~= " " ~ d.text;
			CPDLC.draft(text, "N", "telex", contains(d, "station") ? d.station : dep);
			me.goPage(i, "ATCMENU2");
			return 1;
		}
		return 1;
	},
	renderPage: func(obj, i, page) {
		if (canvas_mcdu.pageSwitch[i].getBoolValue()) {
			if (page == "MSGRECORD" and me.recordCount != size(CPDLC.record)) canvas_mcdu.pageSwitch[i].setBoolValue(0);
			else return;
		}
		obj.defaultHideWithCenter();
		obj.defaultPageNumbers();
		obj["arrowsDepArr"].hide();
		obj["Simple_L0S"].hide();
		obj["Simple_C3B"].hide();
		obj["Simple_C4B"].hide();
		canvas_mcdu.showLeft(obj, -1, -1, -1, -1, -1, 1);
		canvas_mcdu.showLeftS(obj, -1, -1, -1, -1, -1, 1);
		canvas_mcdu.showLeftArrow(obj, -1, -1, -1, -1, -1, 1);
		canvas_mcdu.showRight(obj, -1, -1, -1, -1, -1, -1);
		canvas_mcdu.showRightS(obj, -1, -1, -1, -1, -1, -1);
		canvas_mcdu.showRightArrow(obj, -1, -1, -1, -1, -1, -1);
		canvas_mcdu.showCenter(obj, -1, -1, -1, -1, -1, -1);
		canvas_mcdu.showCenterS(obj, -1, -1, -1, -1, -1, -1);
		obj.standardFontSize();
		obj.colorLeft("wht", "wht", "wht", "wht", "wht", "wht");
		obj.colorLeftS("wht", "wht", "wht", "wht", "wht", "wht");
		obj.colorRight("wht", "wht", "wht", "wht", "wht", "wht");
		obj.colorRightS("wht", "wht", "wht", "wht", "wht", "wht");
		obj.colorCenter("wht", "wht", "wht", "wht", "wht", "wht");
		obj["Simple_L6S"].setText(" ATC MENU");
		obj["Simple_L6"].setText(" RETURN");
		if (page == "DEPARTREQ") {
			var d = me.departData[i];
			obj["Simple_Title"].setText("DEPART REQ");
			canvas_mcdu.showLeft(obj, 1, 1, 1, 1, -1, 1);
			canvas_mcdu.showLeftS(obj, 1, 1, 1, 1, -1, 1);
			canvas_mcdu.showRight(obj, 1, 1, 1, -1, -1, 1);
			canvas_mcdu.showRightS(obj, 1, 1, 1, -1, -1, 1);
			canvas_mcdu.showRightArrow(obj, -1, -1, -1, -1, -1, 1);
			obj.colorLeft("grn", "blu", "blu", "blu", "wht", "wht");
			obj.colorRight("grn", "blu", "blu", "wht", "wht", "blu");
			obj.colorRightS("wht", "wht", "wht", "wht", "wht", "blu");
			obj.colorRightArrow("wht", "wht", "wht", "wht", "wht", "blu");
			var cs = Hoppie.callsign();
			obj["Simple_L1S"].setText(" ATC FLT NBR");
			obj["Simple_L1"].setText(cs == "" ? "--------" : cs);
			var dep = fmgc.FMGCInternal.depApt;
			var arr = fmgc.FMGCInternal.arrApt;
			obj["Simple_R1S"].setText("FROM/TO ");
			obj["Simple_R1"].setText((dep == "" ? "----" : dep) ~ "/" ~ (arr == "" ? "----" : arr) ~ " ");
			obj["Simple_L2S"].setText(" STAND");
			obj["Simple_L2"].setText(contains(d, "stand") ? d.stand : "[    ]");
			obj["Simple_R2S"].setText("ATIS ");
			obj["Simple_R2"].setText(contains(d, "atis") ? d.atis ~ " " : "[ ] ");
			if (!contains(d, "atis")) obj["Simple_R2"].setColor(canvas_mcdu.AMBER);
			obj["Simple_L3S"].setText(" A/C TYPE");
			obj["Simple_L3"].setText(contains(d, "type") ? d.type : me.acType());
			obj["Simple_R3S"].setText("PDC STATION ");
			obj["Simple_R3"].setText((contains(d, "station") ? d.station : (dep == "" ? "[    ]" : dep)) ~ " ");
			obj["Simple_L4S"].setText(" FREE TEXT");
			obj["Simple_L4"].setText(contains(d, "text") ? d.text : "[                ]");
			obj["Simple_R6S"].setText("DEPART REQ ");
			obj["Simple_R6"].setText("DISPL ");
		} elsif (page == "MSGRECORD") {
			obj["Simple_Title"].setText("MSG RECORD");
			var rec = CPDLC.record;
			me.recordCount = size(rec);
			var n = 0;
			for (var k = size(rec) - 1; k >= 0 and n < 5; k -= 1) {
				var m = rec[k];
				n += 1;
				var head = " " ~ m.time ~ (m.dir == "UP" ? " FROM " : " TO ") ~ m.station;
				if (m.dir == "UP" and m.response != nil) head ~= " " ~ m.response;
				obj["Simple_L" ~ n ~ "S"].setText(head);
				var t = string.replace(m.text, "\n", " ");
				obj["Simple_L" ~ n].setText(" " ~ (size(t) > 23 ? substr(t, 0, 23) : t));
				obj["Simple_L" ~ n].setColor(m.dir == "UP" ? canvas_mcdu.WHITE : canvas_mcdu.BLUE);
				obj["Simple_L" ~ n].show();
				obj["Simple_L" ~ n ~ "S"].show();
			}
			if (n == 0) {
				obj["Simple_C3"].setText("NO MESSAGE");
				obj["Simple_C3"].show();
			}
			obj["Simple_R6"].setText("ERASE ALL ");
			obj["Simple_R6"].show();
			obj.colorRight("wht", "wht", "wht", "wht", "wht", "amb");
		}
		canvas_mcdu.pageSwitch[i].setBoolValue(1);
	},
	recordCount: -1,
	returnPage: nil,
};

# notification via the existing (FG multiplayer) path is replaced by Hoppie
notificationSystem.notify = func() {
	if (me.notifyAirport == nil) return 1;
	var err = CPDLC.logon(string.uc(me.notifyAirport));
	return (err == nil) ? 0 : 1;
};
