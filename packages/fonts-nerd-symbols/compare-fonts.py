#!/usr/bin/env python3
"""Compare a font with the official one: the same characters, widths and outlines.

Usage: compare-fonts.py OURS OFFICIAL

Another build of FontForge rounds differently and may place points elsewhere on the same
curve. Where the points differ, this measures how far the outlines are apart.
"""

import sys

import numpy
from fontTools.pens.basePen import BasePen
from fontTools.ttLib import TTFont

# Of 2048 in the height of a line.
LIMIT = 3
STEPS = [step / 8 for step in range(1, 9)]


class Outline(BasePen):
    """Collects the contours of a glyph as short straight lines."""

    def __init__(self, glyphs):
        super().__init__(glyphs)
        self.contours = []

    def _moveTo(self, point):
        self.start = self.last = point
        self.contours.append([])

    def _lineTo(self, point):
        self.contours[-1].append((*self.last, *point))
        self.last = point

    def _qCurveToOne(self, control, end):
        (x0, y0), (x1, y1), (x2, y2) = self.last, control, end
        for t in STEPS:
            a, b, c = (1 - t) ** 2, 2 * t * (1 - t), t * t
            self._lineTo((a * x0 + b * x1 + c * x2, a * y0 + b * y1 + c * y2))

    def _closePath(self):
        self._lineTo(self.start)


def contours(font, name):
    pen = Outline(font.getGlyphSet())
    pen.glyphSet[name].draw(pen)
    return [numpy.array(lines, float) for lines in pen.contours]


def distance(lines, others):
    """How far the points of one contour are at most from the other contour."""
    points = lines[:, None, :2]
    start, along = others[None, :, :2], others[None, :, 2:] - others[None, :, :2]
    length = (along**2).sum(2)
    part = ((points - start) * along).sum(2) / numpy.where(length, length, 1)
    nearest = start + along * part.clip(0, 1)[:, :, None]
    return numpy.sqrt(((points - nearest) ** 2).sum(2).min(1).max())


def area(lines):
    """Negative for the other direction, in which a hole gets filled."""
    x0, y0, x1, y1 = lines.T
    return (x0 * y1 - x1 * y0).sum() / 2


def same_points(ours, name, official, name2):
    points, ends, flags = ours["glyf"][name].getCoordinates(ours["glyf"])
    points2, ends2, flags2 = official["glyf"][name2].getCoordinates(official["glyf"])
    return (
        list(ends) == list(ends2)
        and list(flags) == list(flags2)
        and all(abs(x - x2) <= 1 and abs(y - y2) <= 1
                for (x, y), (x2, y2) in zip(points, points2))
    )


def difference(ours, name, official, name2):
    """What differs between two glyphs, or None."""
    if ours["hmtx"][name][0] != official["hmtx"][name2][0]:
        return "width"
    if same_points(ours, name, official, name2):
        return None
    first, second = contours(ours, name), contours(official, name2)
    if len(first) != len(second):
        return "number of contours"
    for a, b in zip(first, second):
        apart = max(distance(a, b), distance(b, a))
        if apart > LIMIT:
            return f"{apart:.1f} units apart"
        border = numpy.hypot(b[:, 2] - b[:, 0], b[:, 3] - b[:, 1]).sum()
        if abs(area(a) - area(b)) > LIMIT * border:
            return "filled area"
    return None


ours, official = (TTFont(path) for path in sys.argv[1:3])
characters, expected = ours.getBestCmap(), official.getBestCmap()
if characters.keys() != expected.keys():
    other = sorted(characters.keys() ^ expected.keys())
    sys.exit(f"FAIL: {len(other)} characters are only in one font: {[hex(c) for c in other[:10]]}")
wrong = []
for code in expected:
    what = difference(ours, characters[code], official, expected[code])
    if what:
        wrong.append(f"{code:x}: {what}")
if wrong:
    sys.exit(f"FAIL: {len(wrong)} characters look different: {wrong[:10]}")
print(f"ok: {sys.argv[1]} has the {len(expected)} characters of the official font")
