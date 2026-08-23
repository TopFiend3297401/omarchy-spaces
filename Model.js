// Layout maths for the workspace overview. Kept out of the QML so it can be
// reasoned about (and, if it ever matters, unit-tested) on its own.

// Hyprland reports window geometry in GLOBAL layout coordinates, so a window
// on a monitor at x=1920 has at[0] >= 1920. Cards are drawn per monitor, so
// the monitor origin has to come back off before scaling.
function windowRect(ipc, monitor) {
  if (!ipc || !ipc.at || !ipc.size) return null
  var mx = monitor ? monitor.x : 0
  var my = monitor ? monitor.y : 0
  return {
    x: ipc.at[0] - mx,
    y: ipc.at[1] - my,
    w: Math.max(1, ipc.size[0]),
    h: Math.max(1, ipc.size[1])
  }
}

// Choose a column count that keeps cards as large as possible while still
// fitting the available box. Single row is preferred -- it reads as macOS
// Spaces -- but a row of nine 1920-wide cards on a 1920 screen is unusable,
// so wrap once the per-card width drops below `minCard`.
function columnsFor(count, availableWidth, gap, minCard) {
  if (count <= 1) return 1
  for (var cols = count; cols >= 1; cols--) {
    var w = (availableWidth - gap * (cols - 1)) / cols
    if (w >= minCard) return cols
  }
  return 1
}

function rowsFor(count, cols) {
  return Math.max(1, Math.ceil(count / Math.max(1, cols)))
}

// Fit a monitor-shaped card into a width x height box, preserving aspect.
function cardSize(boxW, boxH, aspect) {
  var w = boxW
  var h = w / aspect
  if (h > boxH) { h = boxH; w = h * aspect }
  return { w: Math.max(1, w), h: Math.max(1, h) }
}

// Grid navigation for the arrow keys. Returns the new index, clamped.
function move(index, count, cols, dx, dy) {
  if (count <= 0) return 0
  var i = Math.max(0, Math.min(count - 1, index))
  if (dx) i = Math.max(0, Math.min(count - 1, i + dx))
  if (dy) {
    var next = i + dy * cols
    if (next >= 0 && next < count) i = next
  }
  return i
}

if (typeof module !== "undefined") {
  module.exports = { windowRect: windowRect, columnsFor: columnsFor,
                     rowsFor: rowsFor, cardSize: cardSize, move: move }
}
