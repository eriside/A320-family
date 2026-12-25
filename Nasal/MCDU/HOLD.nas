# A3XX FMGC HOLD page (custom, modelled after the FBW A32NX)
# Hold data: fmgc.HoldDB (per flight plan), guidance: fmgc.Hold (Nasal/FMGC/hold.nas)

var holdPage = {
	title: [nil, nil, nil],
	subtitle: [nil, nil],
	arrowsMatrix: [[0, 0, 0, 0, 0, 0],[0, 0, 0, 0, 0, 0]],
	arrowsColour: [["ack", "ack", "ack", "ack", "ack", "ack"],["ack", "ack", "ack", "ack", "ack", "ack"]],
	L1: [nil, nil, "ack"], # content, title, colour
	L2: [nil, nil, "ack"],
	L3: [nil, nil, "ack"],
	L4: [nil, nil, "ack"],
	L5: [nil, nil, "ack"],
	L6: [nil, nil, "ack"],
	C1: [nil, nil, "ack"],
	C2: [nil, nil, "ack"],
	C3: [nil, nil, "ack"],
	C4: [nil, nil, "ack"],
	C5: [nil, nil, "ack"],
	C6: [nil, nil, "ack"],
	R1: [nil, nil, "ack"],
	R2: [nil, nil, "ack"],
	R3: [nil, nil, "ack"],
	R4: [nil, nil, "ack"],
	R5: [nil, nil, "ack"],
	R6: [nil, nil, "ack"],
	scroll: 0,
	vector: [],
	index: nil,
	computer: nil,
	new: func(computer, waypoint, index = nil) {
		var hp = {parents:[holdPage]};
		hp.computer = computer;
		hp.waypoint = waypoint;
		hp.ident = waypoint.id;
		hp.index = index;
		hp.titleColour = "wht";
		# Existing hold in the F-PLN -> show it, otherwise create a COMPUTED hold in a TMPY F-PLN (FBW)
		if (fmgc.HoldDB.get(hp.tmpyOrActive(), hp.ident) == nil) {
			hp.makeTmpy();
			var plan = hp.tmpyOrActive();
			var idx = hp.findIndex(plan);
			var h = (idx == nil) ? nil : fmgc.HoldDB.computed(plan, idx);
			if (h != nil) {
				fmgc.HoldDB.set(plan, hp.ident, h);
			}
		}
		hp._setupPageWithData();
		return hp;
	},
	del: func() {
		return nil;
	},
	tmpyOrActive: func() {
		return fmgc.flightPlanController.temporaryFlag[me.computer] ? me.computer : 2;
	},
	findIndex: func(plan) {
		var fp = fmgc.flightPlanController.flightplans[plan];
		if (me.index != nil) {
			var w = fp.getWP(me.index);
			if (w != nil and w.id == me.ident) return me.index;
		}
		for (var i = 0; i < fp.getPlanSize(); i += 1) {
			var w = fp.getWP(i);
			if (w != nil and w.id == me.ident) return i;
		}
		return nil;
	},
	hold: func() {
		return fmgc.HoldDB.get(me.tmpyOrActive(), me.ident);
	},
	isActiveHold: func() {
		return fmgc.Hold.activeNode.getBoolValue() and fmgc.Hold.ident == me.ident;
	},
	lastExit: func() {
		# LAST EXIT: UTC / fuel on board when the EXTRA fuel is used up at the current fuel flow
		if (!fmgc.FMGCInternal.blockConfirmed or fmgc.FMGCInternal.extraFuel == nil or fmgc.FMGCInternal.extraFuel <= 0) {
			return "----  ---.-";
		}
		var ff = (getprop("/engines/engine[0]/fuel-flow_pph") or 0) + (getprop("/engines/engine[1]/fuel-flow_pph") or 0);
		if (ff < 500) return "----  ---.-";
		var hrs = fmgc.FMGCInternal.extraFuel * 1000 / ff;
		var t = getprop("/sim/time/utc/hour") * 60 + getprop("/sim/time/utc/minute") + hrs * 60;
		t = math.mod(math.round(t), 1440);
		var fuel = (pts.Consumables.Fuel.totalFuelLbs.getValue() / 1000) - fmgc.FMGCInternal.extraFuel;
		if (acconfig_weight_kgs.getValue()) fuel = fuel * LBS2KGS;
		return sprintf("%02d%02d  %5.1f", int(t / 60), math.mod(t, 60), fuel);
	},
	_setupPageWithData: func() {
		var h = me.hold();
		me.title = ["HOLD", " AT ", me.ident];
		me.arrowsMatrix = [[0, 0, 0, 0, 0, 1], [0, 0, 0, 0, 0, 0]];
		me.arrowsColour = [["ack", "ack", "ack", "ack", "ack", "wht"], ["ack", "ack", "ack", "ack", "ack", "ack"]];
		me.L1 = [nil, nil, "ack"]; me.L2 = [nil, nil, "ack"]; me.L3 = [nil, nil, "ack"];
		me.L4 = [nil, nil, "ack"]; me.L5 = [nil, nil, "ack"];
		me.R1 = [nil, nil, "ack"]; me.R2 = [nil, nil, "ack"]; me.R3 = [nil, nil, "ack"];
		me.R4 = [nil, nil, "ack"]; me.R5 = [nil, nil, "ack"];
		me.C1 = [nil, nil, "ack"]; me.C2 = [nil, nil, "ack"]; me.C3 = [nil, nil, "ack"];
		me.C4 = [nil, nil, "ack"]; me.C5 = [nil, nil, "ack"];

		if (h == nil) {
			me.C3 = ["NO HOLD", nil, "wht"];
			me.updateTmpy();
			return;
		}

		me.L1 = [sprintf("%03.0f°", h.crs), "INB CRS", "blu"];
		me.L2 = [h.left ? "L" : "R", " TURN", "blu"];
		var gs = math.max(pts.Velocities.groundspeedKt.getValue(), 150);
		if (h.isDist) {
			me.L3 = [sprintf("%3.1f/%3.1f", h.dist / gs * 60, h.dist), "TIME/DIST", "blu"];
		} else {
			me.L3 = [sprintf("%3.1f/%3.1f", h.time, h.time / 60 * gs), "TIME/DIST", "blu"];
		}

		if (me.waypoint.fly_type == "Hold") {
			me.R1 = ["COMPUTED ", nil, h.computed ? "wht" : "blu"];
			me.R2 = ["DATABASE ", nil, h.computed ? "blu" : "wht"];
			me.arrowsMatrix[1][0] = h.computed ? 0 : 1;
			me.arrowsMatrix[1][1] = h.computed ? 1 : 0;
			me.arrowsColour[1][0] = "blu";
			me.arrowsColour[1][1] = "blu";
		} else {
			me.R1 = ["COMPUTED ", nil, "wht"];
		}

		if (me.isActiveHold() and !fmgc.flightPlanController.temporaryFlag[me.computer]) {
			if (fmgc.Hold.exitRequested) {
				me.R1 = ["RESUME HOLD*", nil, "amb"];
				me.C3 = ["EXIT AT FIX", nil, "grn"];
			} else {
				me.R1 = ["IMM EXIT*", nil, "amb"];
			}
			me.arrowsMatrix[1][0] = 0;
		}

		me.C4 = ["LAST EXIT", nil, "wht"];
		me.C5 = [me.lastExit(), "UTC    FUEL", "wht"];
		me.updateTmpy();
	},
	makeTmpy: func() {
		if (!fmgc.flightPlanController.temporaryFlag[me.computer]) {
			fmgc.flightPlanController.createTemporaryFlightPlan(me.computer);
		}
	},
	updateTmpy: func() {
		if (fmgc.flightPlanController.temporaryFlag[me.computer]) {
			me.L6 = [" F-PLN", " TMPY", "yel"];
			me.R6 = ["INSERT ", " TMPY", "yel"];
			me.arrowsColour[0][5] = "yel";
			me.arrowsMatrix[1][5] = 1;
			me.arrowsColour[1][5] = "yel";
			me.titleColour = "yel";
		} else {
			me.L6 = [" RETURN", nil, "wht"];
			me.R6 = [nil, nil, "ack"];
			me.arrowsColour[0][5] = "wht";
			me.arrowsMatrix[1][5] = 0;
			me.titleColour = "wht";
		}
		canvas_mcdu.pageSwitch[me.computer].setBoolValue(0);
	},
	# Edits are done in a TMPY F-PLN (FBW)
	editHold: func(f) {
		me.makeTmpy();
		var plan = me.tmpyOrActive();
		var h = fmgc.HoldDB.get(plan, me.ident);
		if (h == nil) return 0;
		var n = {crs: h.crs, left: h.left, time: h.time, dist: h.dist, isDist: h.isDist, computed: h.computed};
		f(n);
		fmgc.HoldDB.set(plan, me.ident, n);
		mcdu_scratchpad.scratchpads[me.computer].empty();
		me._setupPageWithData();
		return 1;
	},
	pushbuttonLeft: func(index) {
		me.scratchpad = mcdu_scratchpad.scratchpads[me.computer].scratchpad;
		if (me.hold() == nil) {
			mcdu_message(me.computer, "NOT ALLOWED");
			return;
		}
		if (index == 1) {
			var v = num(me.scratchpad);
			if (size(me.scratchpad) >= 1 and size(me.scratchpad) <= 3 and v != nil and v >= 0 and v <= 360) {
				me.editHold(func(n) { n.crs = math.mod(int(v), 360); n.computed = 1; });
			} else {
				mcdu_message(me.computer, "FORMAT ERROR");
			}
		} else if (index == 2) {
			if (me.scratchpad == "L" or me.scratchpad == "R") {
				var l = (me.scratchpad == "L") ? 1 : 0;
				me.editHold(func(n) { n.left = l; n.computed = 1; });
			} else {
				mcdu_message(me.computer, "FORMAT ERROR");
			}
		} elsif (index == 3) {
			# "1.5" or "1.5/" = time (min), "/6" = distance (NM)
			var parts = split("/", me.scratchpad);
			var t = size(parts) >= 1 ? num(parts[0]) : nil;
			var d = size(parts) == 2 ? num(parts[1]) : nil;
			if ((size(parts) == 1 or (size(parts) == 2 and parts[1] == "")) and t != nil and t > 0 and t <= 9.9) {
				me.editHold(func(n) { n.time = t; n.isDist = 0; n.computed = 1; });
			} elsif (size(parts) == 2 and parts[0] == "" and d != nil and d > 0 and d <= 99.9) {
				me.editHold(func(n) { n.dist = d; n.isDist = 1; n.computed = 1; });
			} else {
				mcdu_message(me.computer, "FORMAT ERROR");
			}
		} else {
			mcdu_message(me.computer, "NOT ALLOWED");
		}
	},
	pushbuttonRight: func(index) {
		me.scratchpad = mcdu_scratchpad.scratchpads[me.computer].scratchpad;
		if (size(me.scratchpad) != 0 and index != 6) {
			mcdu_message(me.computer, "NOT ALLOWED");
			return;
		}
		if (index == 1 and me.isActiveHold() and !fmgc.flightPlanController.temporaryFlag[me.computer]) {
			if (fmgc.Hold.exitRequested) {
				fmgc.Hold.resume();
			} else {
				fmgc.Hold.immExit();
			}
			me._setupPageWithData();
		} elsif ((index == 1 or index == 2) and me.waypoint.fly_type == "Hold") {
			me.makeTmpy();
			var plan = me.tmpyOrActive();
			var idx = me.findIndex(plan);
			if (idx == nil) { mcdu_message(me.computer, "NOT ALLOWED"); return; }
			if (index == 2) {
				fmgc.HoldDB.set(plan, me.ident, fmgc.HoldDB.computed(plan, idx)); # database values
			} else {
				var h = fmgc.HoldDB.get(plan, me.ident);
				fmgc.HoldDB.set(plan, me.ident, {crs: h.crs, left: h.left, time: fmgc.HoldDB.defaultTime(), dist: 0, isDist: 0, computed: 1});
			}
			me._setupPageWithData();
		} elsif (index == 6) {
			if (fmgc.flightPlanController.temporaryFlag[me.computer]) {
				fmgc.flightPlanController.destroyTemporaryFlightPlan(me.computer, 1);
				me._setupPageWithData();
				setprop("/MCDU[" ~ me.computer ~ "]/page", "F-PLNA");
			} else {
				mcdu_message(me.computer, "NOT ALLOWED");
			}
		} else {
			mcdu_message(me.computer, "NOT ALLOWED");
		}
	},
};
