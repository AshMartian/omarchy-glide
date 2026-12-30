function step(pending, x, y) {
  var delta = Math.abs(x) > Math.abs(y) ? -x : y;
  if (!isFinite(delta)) return { pending: 0, direction: '' };
  pending += delta;
  if (Math.abs(pending) < 18) return { pending: pending, direction: '' };
  var direction = pending < 0 ? 'r' : 'l';
  return { pending: pending - (pending < 0 ? -18 : 18), direction: direction };
}
// Limit repeated moves in one direction while retaining immediate reversals.
function limitedStep(pending, x, y, lastTime, lastDirection, now) {
  var delta = Math.abs(x) > Math.abs(y) ? -x : y;
  if (!isFinite(delta) || delta === 0) return { pending: pending, direction: '' };
  var direction = delta < 0 ? 'r' : 'l';
  if (direction === lastDirection && now - lastTime < 150)
    return { pending: 0, direction: '' };
  var result = step(pending, x, y);
  if (result.direction && Math.abs(result.pending) >= 18) result.pending = 0;
  return result;
}
function indicatorX(pointer, barWidth, bubbleWidth, deadzoneWidth) {
  var x = Math.max(2, Math.min(barWidth - bubbleWidth - 2, pointer - bubbleWidth / 2));
  if (deadzoneWidth <= 0) return x;
  var left = barWidth / 2 - deadzoneWidth / 2 - 8;
  var right = barWidth / 2 + deadzoneWidth / 2 + 8;
  if (x < right && x + bubbleWidth > left)
    x = pointer <= barWidth / 2 ? left - bubbleWidth : right;
  return Math.max(2, Math.min(barWidth - bubbleWidth - 2, x));
}
if (typeof module !== 'undefined') module.exports = { step: step, limitedStep: limitedStep, indicatorX: indicatorX };

// Gesture accumulator extracted from the original top-bar navigation.
// Glide stores percentage values in its shared settings file.
function bounded(value, fallback, low, high) {
  var number = typeof value === 'number' ? value : NaN;
  return isFinite(number) ? Math.max(low, Math.min(high, number)) : fallback;
}
function settings(data) {
  data = data && typeof data === 'object' ? data : {};
  return {
    fourFingerEnabled: data.fourFingerEnabled !== false,
    edgeLaunchpad: data.edgeLaunchpad !== false,
    overviewEnabled: data.overviewEnabled !== false,
    fourFingerSensitivity: bounded(data.fourFingerSensitivity, 0.65, 0.1, 2),
    fourFingerReverse: data.fourFingerReverse === true,
    fourFingerInertia: data.fourFingerInertia !== false,
    fourFingerMomentum: bounded(data.fourFingerMomentum, 0.35, 0, 1),
    barEnabled: data.barEnabled !== false,
    barReverse: data.barReverse === true,
    barSensitivity: bounded(data.barSensitivity, 100, 25, 300),
    barRepeatDelay: Math.round(bounded(data.barRepeatDelay, 180, 80, 600))
  };
}
function parseSettings(raw) {
  try { return settings(JSON.parse(raw)); } catch (e) { return settings({}); }
}
function configuredStep(pending, x, y, lastTime, lastDirection, now, preferences) {
  var config = settings(preferences);
  if (!config.barEnabled) return { pending: 0, direction: '' };
  var multiplier = config.barSensitivity / 100 * (config.barReverse ? -1 : 1);
  x *= multiplier;
  y *= multiplier;
  var delta = Math.abs(x) > Math.abs(y) ? -x : y;
  if (!isFinite(delta) || delta === 0) return { pending: pending, direction: '' };
  var direction = delta < 0 ? 'r' : 'l';
  if (direction === lastDirection && now - lastTime < config.barRepeatDelay)
    return { pending: 0, direction: '' };
  // Reversing the fingers should reverse navigation without stale buildup.
  if (pending * delta < 0) pending = 0;
  var result = step(pending, x, y);
  if (result.direction && Math.abs(result.pending) >= 18) result.pending = 0;
  return result;
}
if (typeof module !== 'undefined') {
  module.exports.settings = settings;
  module.exports.parseSettings = parseSettings;
  module.exports.configuredStep = configuredStep;
}
