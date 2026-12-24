"""Turns Devil Music's own signs (24x24 SVG line icons) into one Kotlin file of ImageVectors.

usage: python tools/signs.py <icons folder> <out .kt>
Only <path> elements with fill, stroke, stroke-width and fill-opacity are used in the set; anything else is an error.
"""
import re, sys, pathlib
import xml.etree.ElementTree as ET

NAMES = {
    'home0': 's-home-0', 'home1': 's-home-1', 'search': 'search', 'shelf0': 's-shelf-0', 'shelf1': 's-shelf-1',
    'load0': 's-load-0', 'load1': 's-load-1', 'heart0': 's-heart-0', 'heart1': 's-heart-1', 'gear': 'gear', 'clock': 's-clock-0',
    'play': 'play', 'pause': 'pause', 'next': 'next', 'back': 'back', 'shuffle': 'shuffle', 'loop': 'loop', 'loop1': 'loop1',
    'smart': 'smart', 'words': 'words', 'list': 'list', 'sound': 'sound', 'moon': 'moon', 'more': 'dots', 'plus': 'plus',
    'check': 'check', 'close': 'close', 'left': 'left', 'right': 'right', 'trash': 'trash', 'pen': 'pen', 'person': 'person',
    'note': 'note', 'disc': 'disc', 'after': 'after', 'link': 'link', 'done1': 's-done-1', 'speed': 'speed', 'stats': 'stats',
    'folder': 'folder', 'globe': 'globe', 'phone': 'phone', 'tone': 'tone', 'wave': 'wave', 'turn': 'turn', 'film': 'film',
    'mic': 'mic', 'look': 's-look-0', 'card': 'card', 'grow': 'grow', 'share': 'share', 'ear': 'ear', 'files': 's-files-0', 'photo': 'photo', 'pin': 'pin', 'sort': 'sort',
}

def vector(name, file):
    root = ET.parse(file).getroot()
    ns = '{http://www.w3.org/2000/svg}'
    box = [float(v) for v in root.get('viewBox').split()]
    base = {k: root.get(k) for k in ('fill', 'stroke', 'stroke-width')}
    paths = []
    def walk(node, style):
        for child in node:
            tag = child.tag.replace(ns, '')
            own = dict(style); own.update({k: child.get(k) for k in ('fill', 'stroke', 'stroke-width', 'fill-opacity', 'opacity', 'fill-rule') if child.get(k) is not None})
            if tag == 'g':
                if child.get('transform'): raise SystemExit(f'{file}: transform')
                walk(child, own); continue
            if tag == 'path': d = child.get('d')
            elif tag == 'circle':
                x, y, r = (float(child.get(k)) for k in ('cx', 'cy', 'r')); d = f'M{x-r} {y}a{r} {r} 0 1 0 {2*r} 0a{r} {r} 0 1 0 {-2*r} 0z'
            elif tag == 'rect':
                x, y, w, h = (float(child.get(k, 0)) for k in ('x', 'y', 'width', 'height')); r = float(child.get('rx', 0))
                d = f'M{x+r} {y}h{w-2*r}a{r} {r} 0 0 1 {r} {r}v{h-2*r}a{r} {r} 0 0 1 {-r} {r}h{-(w-2*r)}a{r} {r} 0 0 1 {-r} {-r}v{-(h-2*r)}a{r} {r} 0 0 1 {r} {-r}z' if r else f'M{x} {y}h{w}v{h}h{-w}z'
            else: raise SystemExit(f'{file}: <{tag}>')
            paths.append((d, own))
    walk(root, base)
    lines = []
    for d, s in paths:
        fill = s.get('fill') not in (None, 'none'); stroke = s.get('stroke') not in (None, 'none')
        alpha = float(s.get('opacity') or 1)
        lines.append(f'        Line("{d}", {float(s.get("fill-opacity") or 1) * alpha if fill else 0:g}f, {float(s.get("stroke-width") or 1) if stroke else 0:g}f, {"true" if s.get("fill-rule") == "evenodd" else "false"}),')
    return f'    val {name} by sign({box[2]:g}f,\n' + '\n'.join(lines) + '\n    )'

icons, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
own = pathlib.Path(__file__).resolve().parent / 'icons'
body = '\n'.join(vector(k, next(p for p in (own / f'{v}.svg', icons / f'{v}.svg') if p.exists())) for k, v in NAMES.items())
out.write_text('''// Made by tools/signs.py from Devil Music's own set of signs. Do not edit by hand.
package com.pronexsteam.devilmusic.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.dp

private class Line(val path: String, val fill: Float, val stroke: Float, val evenOdd: Boolean)

private fun sign(box: Float, vararg lines: Line) = lazy(LazyThreadSafetyMode.NONE) {
    ImageVector.Builder(defaultWidth = 24.dp, defaultHeight = 24.dp, viewportWidth = box, viewportHeight = box).apply {
        for (line in lines) addPath(
            pathData = PathParser().parsePathString(line.path).toNodes(),
            pathFillType = if (line.evenOdd) PathFillType.EvenOdd else PathFillType.NonZero,
            fill = if (line.fill > 0f) SolidColor(Color.Black) else null,
            fillAlpha = line.fill,
            stroke = if (line.stroke > 0f) SolidColor(Color.Black) else null,
            strokeLineWidth = line.stroke,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        )
    }.build()
}

/** The app's signs: a line at rest (0), solid when chosen (1). */
object Signs {
''' + body + '\n}\n', encoding='utf-8', newline='\n')
print(len(NAMES), 'signs')
