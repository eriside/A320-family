# A320 windshield rain and wipers (custom)
# FG's /environment/rain-norm comes from the weather station (METAR) and does not depend on altitude,
# so the glass effect showed rain drops in cruise. Here a windshield value is derived from it:
#  - no liquid rain below freezing (OAT < 0 deg C, faded out between +2 and -2 deg C)
#  - no rain more than 1000 ft above the base of the precipitating cloud layer
# The wipers clear the swept area (mask texture Models/Fuselage/res/windshield-wiper-mask.png).

var wsRainNorm = props.globals.getNode("/environment/rain-norm", 1);
var wsOat = props.globals.getNode("/environment/temperature-degc", 1);
var wsPrecipLevel = props.globals.getNode("/environment/params/precipitation-level-ft", 1);
var wsAltitude = props.globals.getNode("/position/altitude-ft", 1);
var wsRain = props.globals.initNode("/environment/aircraft-effects/rain-norm-windshield", 0, "DOUBLE");
var wsUseWipers = props.globals.initNode("/environment/aircraft-effects/use-wipers", 0, "INT");
var wsWiperL = props.globals.getNode("/controls/switches/wiperLspd", 1);
var wsWiperR = props.globals.getNode("/controls/switches/wiperRspd", 1);

var wsClamp01 = func(x) { return x < 0 ? 0 : (x > 1 ? 1 : x); };

var windshieldUpdate = func {
	var target = wsRainNorm.getValue() or 0;
	var t = wsOat.getValue();
	if (t != nil) target *= wsClamp01((t + 2) / 4);
	var lvl = wsPrecipLevel.getValue() or 0;
	if (lvl > 0) target *= wsClamp01(1 - ((wsAltitude.getValue() or 0) - lvl) / 1000);
	# drops build up / dry out over about 20 s
	var cur = wsRain.getValue();
	var step = 0.025; # per 0.5 s
	if (target > cur) cur = math.min(cur + step, target);
	else cur = math.max(cur - step, target);
	wsRain.setDoubleValue(cur);
	wsUseWipers.setIntValue((wsWiperL.getValue() or 0) != 0 or (wsWiperR.getValue() or 0) != 0);
};

var windshieldTimer = maketimer(0.5, windshieldUpdate);
windshieldTimer.simulatedTime = 1;
setlistener("/sim/signals/fdm-initialized", func { windshieldTimer.start(); }, 0, 0);
