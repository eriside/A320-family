# Copyright (c) 2020 Matthew Maring (mattmaring)

var altSet = props.globals.getNode("it-autoflight/input/alt", 1);
var brgDistResult = nil;

var progGENInput = func(key, i) {
	var scratchpad = mcdu_scratchpad.scratchpads[i].scratchpad;
	if (key == "R4") {
		if (scratchpad == "CLR") {
			bearingDistances[i].selectedPoint = nil;
			bearingDistances[i].displayID = nil;
			mcdu_scratchpad.scratchpads[i].empty();
		} else {
			brgDistResult = bearingDistances[i].newPoint(mcdu_scratchpad.scratchpads[i].scratchpad);
			if (brgDistResult != 1) {
				mcdu_message(i, "NOT IN DATA BASE");
			} else {
				mcdu_scratchpad.scratchpads[i].empty();
			}
		}
	}
}

# Phase change after a new CRZ FL entry (FBW handleNewCruiseAltitudeEntered)
var progResumeCruise = func(newFl) {
	var ph = fmgc.FMGCInternal.phase;
	var curFl = math.round(pts.Instrumentation.Altimeter.indicatedFt.getValue() / 100);
	var newPh = ph;
	if (ph == 5) {
		newPh = 2;
	} else if (ph == 4 and curFl < newFl) {
		newPh = 2;
	} else if ((ph == 2 or ph == 4) and curFl > newFl) {
		newPh = 3;
	}
	if (newPh != ph) {
		fmgc.FMGCInternal.phase = newPh;
		fmgc.FMGCNodes.phase.setValue(newPh);
		systems.PNEU.pressMode.setValue(newPh == 3 ? "CR" : "TO");
		setprop("/FMGC/internal/activate-once", 0);
		setprop("/FMGC/internal/activate-twice", 0);
		fmgc.FMGCInternal.decel = 0;
	}
}

# CRZ FL entry on PROG L1 (custom, logic from FBW trySetCruiseFl)
var progCrzInput = func(i) {
	var scratchpad = mcdu_scratchpad.scratchpads[i].scratchpad;
	if (scratchpad == "CLR") {
		mcdu_message(i, "NOT ALLOWED");
		return;
	}
	var crz = (left(scratchpad, 2) == "FL") ? substr(scratchpad, 2) : scratchpad;
	if (size(crz) < 1 or size(crz) > 5 or find(".", crz) != -1 or int(crz) == nil) {
		mcdu_message(i, "FORMAT ERROR");
		return;
	}
	var fl = int(crz);
	if (fl >= 1000) { fl = int(fl / 100); }
	if (fl <= 0 or fl > fmgc.MAX_CRZ_FL) {
		mcdu_message(i, "ENTRY OUT OF RANGE");
		return;
	}
	var ph = fmgc.FMGCInternal.phase;
	var newCrzMsg = 0;
	if (ph >= 2 and ph < 7) {
		# in flight the CRZ FL can not be below the FCU altitude
		var fcuFl = int(math.max(0, altSet.getValue()) / 100);
		if (fl < fcuFl) {
			fl = fcuFl;
			newCrzMsg = (ph >= 3);
		}
	}
	if (fl <= 0 or fl > fmgc.MAX_CRZ_FL) {
		mcdu_message(i, "ENTRY OUT OF RANGE");
		return;
	}
	mcdu_scratchpad.scratchpads[i].empty();
	fmgc.setCruiseLevel(fl);
	if (newCrzMsg) {
		fmgc.newCrzAltMsg(fl * 100);
	}
	progResumeCruise(fl);
}

var progTOInput = func(key, i) {
	if (key == "L1") { progCrzInput(i); }
}

var progCLBInput = func(key, i) {
	if (key == "L1") { progCrzInput(i); }
}

var progCRZInput = func(key, i) {
	if (key == "L1") { progCrzInput(i); }
}

var progDESInput = func(key, i) {
	if (key == "L1") { progCrzInput(i); }
}
