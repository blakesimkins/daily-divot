"""Dimple golfer avatars: a small face kit + the cast presets.
Run: python3 avatars.py OUTDIR  -> OUTDIR/<id>.svg and OUTDIR/cast.json
Every avatar is 120x120, Cartoon + Clay look (clay gradients, thin ink outlines)."""
import json, os, sys

INK = "#2B2A33"
SW = 2.4

def shade(hexc, f):
    h = hexc.lstrip('#'); r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    if f >= 0:
        r, g, b = [int(c + (255 - c) * f) for c in (r, g, b)]
    else:
        r, g, b = [int(c * (1 + f)) for c in (r, g, b)]
    return '#%02X%02X%02X' % (r, g, b)

SKIN = {'porcelain': '#F7D9C0', 'peach': '#F2C7A3', 'tan': '#E8A878', 'olive': '#D4956A',
        'brown': '#B06E45', 'deep': '#7A4A2E', 'green': '#8ED16E', 'blue': '#8FB8F0'}
HEADS = {'round': (28, 28, 60), 'wide': (36, 31, 61), 'long': (23, 30, 58)}

def grad(i, name, c, light=.35, dark=-.18):
    return (f'<radialGradient id="{i}-{name}" cx="38%" cy="30%" r="80%">'
            f'<stop offset="0" stop-color="{shade(c, light)}"/><stop offset="1" stop-color="{shade(c, dark)}"/></radialGradient>')

def fit(rx, top):
    # parts are drawn for a round head (rx 28, top 32); stretch to this head
    return f'transform="translate(60 {top - 32}) scale({rx / 28:.3f} 1) translate(-60 0)"'

def avatar(a):
    i = a['id']; skin = SKIN[a.get('skin', 'peach')]; rx, ry, cy = HEADS[a.get('head', 'round')]
    top = cy - ry; F = fit(rx, top); hair = a.get('hairColor', '#3B2A22'); hat = a.get('hatColor', '#E8574A')
    shirt = a.get('shirt', '#5DA9F5'); bg = a.get('bg', '#8FD3FF')
    d = [grad(i, 'bg', bg, .45, -.05), grad(i, 'skin', skin), grad(i, 'hair', hair, .25, -.15),
         f'<clipPath id="{i}-clip"><circle cx="60" cy="60" r="57"/></clipPath>']
    o = []
    add = o.append
    # --- behind the head
    hb = a.get('hair')
    if hb == 'long':
        add(f'<g {F}><path d="M30 56 Q26 26 60 26 Q94 26 90 56 L95 100 Q78 92 60 92 Q42 92 25 100 Z" fill="url(#{i}-hair)"/></g>')
    if hb == 'afro':
        add(f'<g {F}><circle cx="60" cy="46" r="38" fill="url(#{i}-hair)"/></g>')
    if hb == 'ponytail':
        add(f'<path d="M{60 + rx - 6} {top + 10} Q{60 + rx + 26} {top + 16} {60 + rx + 20} {top + 52} Q{60 + rx + 12} {top + 38} {60 + rx} {top + 32} Z" fill="url(#{i}-hair)"/>')
    if hb == 'pigtails':
        add(f'<circle cx="{60 - rx - 6}" cy="{cy - 4}" r="10" fill="url(#{i}-hair)"/><circle cx="{60 + rx + 6}" cy="{cy - 4}" r="10" fill="url(#{i}-hair)"/>')
    # --- body
    build = a.get('build', 'normal')
    body = {'wide': "M-2 124 C2 94 30 84 60 84 C90 84 118 94 122 124 Z",
            'normal': "M18 124 C22 102 40 94 60 94 C80 94 98 102 102 124 Z",
            'narrow': "M32 124 C33 106 44 99 60 99 C76 99 87 106 88 124 Z"}[build]
    add(f'<rect x="53" y="{cy + ry - 10}" width="14" height="{100 - cy - ry + 10}" fill="{shade(skin, -.12)}"/>')
    add(f'<path d="{body}" fill="{shirt}"/>')
    ny = {'wide': 86, 'normal': 95, 'narrow': 100}[build]
    col = a.get('collar', 'polo')
    if col == 'polo':
        add(f'<path d="M50 {ny} L60 {ny + 11} L70 {ny}" fill="#F7F1E8"/>')
    elif col == 'crew':
        add(f'<path d="M50 {ny} Q60 {ny + 8} 70 {ny}" fill="none"/>')
    elif col == 'suit':
        add(f'<path d="M48 {ny} L60 {ny + 16} L72 {ny} Z" fill="#F7F1E8"/>')
    # ears
    if not a.get('noEars'):
        add(f'<ellipse cx="{60 - rx + 1}" cy="{cy + 2}" rx="5" ry="7" fill="{shade(skin, -.08)}"/>')
        add(f'<ellipse cx="{60 + rx - 1}" cy="{cy + 2}" rx="5" ry="7" fill="{shade(skin, -.08)}"/>')
    # head
    add(f'<ellipse cx="60" cy="{cy}" rx="{rx}" ry="{ry}" fill="url(#{i}-skin)"/>')
    if a.get('chin'):
        add(f'<path d="M{60 - rx * .5} {cy + ry - 3} Q60 {cy + ry + 6} {60 + rx * .5} {cy + ry - 3}" fill="none"/>')
    # --- facial hair (beard under mouth)
    fh = a.get('facial')
    if fh == 'beard':
        add(f'<path d="M{60 - rx + 2} {cy} Q{60 - rx + 4} {cy + ry + 14} 60 {cy + ry + 16} Q{60 + rx - 4} {cy + ry + 14} {60 + rx - 2} {cy} Q{60 + rx - 8} {cy + 8} 60 {cy + 10} Q{60 - rx + 8} {cy + 8} {60 - rx + 2} {cy} Z" fill="url(#{i}-hair)"/>')
    if fh == 'longbeard':
        add(f'<path d="M{60 - rx + 2} {cy} Q{60 - rx} {cy + ry + 34} 60 {cy + ry + 40} Q{60 + rx} {cy + ry + 34} {60 + rx - 2} {cy} Q{60 + rx - 8} {cy + 8} 60 {cy + 10} Q{60 - rx + 8} {cy + 8} {60 - rx + 2} {cy} Z" fill="url(#{i}-hair)"/>')
    if fh == 'goatee':
        add(f'<path d="M54 {cy + ry - 6} Q60 {cy + ry + 6} 66 {cy + ry - 6} Z" fill="url(#{i}-hair)"/>')
    # --- hair on top
    if hb in ('short', 'ponytail', 'long', 'pigtails'):
        add(f'<g {F}><path d="M32 52 Q30 28 60 28 Q90 28 88 52 Q82 39 60 39 Q38 39 32 52 Z" fill="url(#{i}-hair)"/></g>')
    if hb == 'sidepart':
        add(f'<g {F}><path d="M32 52 Q28 26 58 26 Q92 26 88 52 Q84 40 70 36 Q50 42 32 52 Z" fill="url(#{i}-hair)"/></g>')
    if hb == 'pompadour':
        add(f'<g {F}><path d="M32 48 Q26 20 56 16 Q86 12 92 30 Q92 40 88 50 Q82 36 60 36 Q40 38 32 48 Z" fill="url(#{i}-hair)"/></g>')
    if hb == 'curly':
        add(f'<g {F}>' + ''.join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="url(#{i}-hair)"/>' for x, y, r in
             [(36, 42, 9), (46, 32, 10), (60, 28, 11), (74, 32, 10), (84, 42, 9)]) + '</g>')
    if hb == 'granny':
        add(f'<g {F}>' + ''.join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="url(#{i}-hair)"/>' for x, y, r in
             [(60, 20, 10), (38, 40, 10), (50, 32, 11), (70, 32, 11), (82, 40, 10)]) + '</g>')
    if hb == 'afro':
        add(f'<g {F}><path d="M32 50 Q34 36 46 36 Q60 32 74 36 Q86 36 88 50" fill="none"/></g>')
    if hb == 'mohawk':
        add(f'<g {F}><path d="M52 36 L48 22 L55 26 L56 10 L62 22 L68 8 L68 24 L75 18 L70 36 Z" fill="url(#{i}-hair)"/></g>')
    if hb == 'capfringe':
        for sg in (-1, 1):
            x0 = 60 + sg * rx
            add(f'<path d="M{x0 + sg * 3} {cy + 4} Q{x0 + sg * 6} {cy - 14} {x0 - sg * 6} {cy - 18} L{x0 - sg * 16} {cy - 14} Q{x0 - sg * 10} {cy - 10} {x0 - sg * 9} {cy - 4} Q{x0 - sg * 4} {cy - 6} {x0 - sg * 2} {cy + 6} Z" fill="url(#{i}-hair)"/>')
    if hb == 'bald':
        add(f'<ellipse cx="{60 - rx * .35}" cy="{top + 8}" rx="6" ry="3" fill="#fff" opacity=".6" stroke="none"/>')
    if hb == 'tufts':
        add(f'<ellipse cx="{60 - rx + 3}" cy="{cy - 8}" rx="6" ry="9" fill="url(#{i}-hair)"/><ellipse cx="{60 + rx - 3}" cy="{cy - 8}" rx="6" ry="9" fill="url(#{i}-hair)"/>')
        add(f'<ellipse cx="{60 - rx * .35}" cy="{top + 8}" rx="6" ry="3" fill="#fff" opacity=".6" stroke="none"/>')
    if hb == 'braids':
        add(f'<g {F}><path d="M32 52 Q30 28 60 28 Q90 28 88 52 Q82 39 60 39 Q38 39 32 52 Z" fill="url(#{i}-hair)"/></g>')
        for x in (60 - rx - 2, 60 + rx - 6):
            add(f'<rect x="{x}" y="{cy - 6}" width="8" height="44" rx="4" fill="url(#{i}-hair)"/>')
    # --- face
    ex = rx * .4; ey = cy + 2
    eyes = a.get('eyes', 'dot')
    if eyes == 'dot':
        for s in (-1, 1):
            add(f'<circle cx="{60 + s * ex:.1f}" cy="{ey}" r="3.4" fill="{INK}" stroke="none"/><circle cx="{60 + s * ex + 1.2:.1f}" cy="{ey - 1.2}" r="1.1" fill="#fff" stroke="none"/>')
    elif eyes == 'color':
        ec = a.get('eyeColor', '#3F8FE0')
        for s in (-1, 1):
            add(f'<ellipse cx="{60 + s * ex:.1f}" cy="{ey}" rx="4.6" ry="5" fill="#fff" stroke-width="1.6"/><circle cx="{60 + s * ex:.1f}" cy="{ey + .5}" r="3.2" fill="{ec}" stroke="none"/><circle cx="{60 + s * ex:.1f}" cy="{ey + .5}" r="1.5" fill="{INK}" stroke="none"/><circle cx="{60 + s * ex + 1.3:.1f}" cy="{ey - 1}" r="1" fill="#fff" stroke="none"/>')
    elif eyes == 'happy':
        for s in (-1, 1):
            add(f'<path d="M{60 + s * ex - 4:.1f} {ey + 1} Q{60 + s * ex:.1f} {ey - 4} {60 + s * ex + 4:.1f} {ey + 1}" fill="none"/>')
    elif eyes == 'big':
        for s in (-1, 1):
            add(f'<ellipse cx="{60 + s * ex:.1f}" cy="{ey - 2}" rx="6" ry="7.5" fill="#fff"/><circle cx="{60 + s * ex:.1f}" cy="{ey - 1}" r="3.6" fill="{INK}" stroke="none"/><circle cx="{60 + s * ex + 1.2:.1f}" cy="{ey - 2.4}" r="1.2" fill="#fff" stroke="none"/>')
    elif eyes == 'wink':
        add(f'<circle cx="{60 - ex:.1f}" cy="{ey}" r="3.4" fill="{INK}" stroke="none"/>')
        add(f'<path d="M{60 + ex - 4:.1f} {ey} L{60 + ex + 4:.1f} {ey}" fill="none"/>')
    if a.get('brows'):
        for s in (-1, 1):
            add(f'<path d="M{60 + s * ex - 5:.1f} {ey - 8 + (1 if s < 0 else 0)} L{60 + s * ex + 5:.1f} {ey - 8 - (0 if s < 0 else 1)}" fill="none" stroke-width="3.2"/>')
    gl = a.get('glasses')
    if gl == 'round':
        add(f'<circle cx="{60 - ex:.1f}" cy="{ey}" r="7.5" fill="#fff" fill-opacity=".4"/><circle cx="{60 + ex:.1f}" cy="{ey}" r="7.5" fill="#fff" fill-opacity=".4"/><path d="M{60 - ex + 7.5:.1f} {ey} L{60 + ex - 7.5:.1f} {ey}" fill="none"/>')
    elif gl == 'shades':
        for s in (-1, 1):
            add(f'<rect x="{60 + s * ex - 8:.1f}" y="{ey - 6}" width="16" height="11" rx="5" fill="{INK}"/><path d="M{60 + s * ex - 4:.1f} {ey - 3} L{60 + s * ex - 1:.1f} {ey - 3}" stroke="#fff" stroke-width="1.6"/>')
        add(f'<path d="M{60 - ex + 8:.1f} {ey - 2} L{60 + ex - 8:.1f} {ey - 2}" fill="none"/>')
    elif gl == 'cateye':
        for s in (-1, 1):
            add(f'<path d="M{60 + s * (ex + 9):.1f} {ey - 3} Q{60 + s * ex:.1f} {ey - 9} {60 + s * (ex - 8):.1f} {ey - 2} Q{60 + s * ex:.1f} {ey + 7} {60 + s * (ex + 8):.1f} {ey + 3} Z" fill="#fff" fill-opacity=".45"/>')
    elif gl == 'star':
        for s in (-1, 1):
            cx_ = 60 + s * ex
            pts = []
            import math
            for k in range(10):
                r_ = 9 if k % 2 == 0 else 4
                ang = -math.pi / 2 + k * math.pi / 5
                pts.append(f'{cx_ + r_ * math.cos(ang):.1f},{ey + r_ * math.sin(ang):.1f}')
            add(f'<polygon points="{" ".join(pts)}" fill="#FFD23F"/>')
    elif gl == 'patch':
        add(f'<path d="M{60 - rx + 2} {ey - 12} L{60 + rx - 2} {ey - 4}" fill="none"/><ellipse cx="{60 + ex:.1f}" cy="{ey}" rx="7" ry="6" fill="{INK}"/>')
    # cheeks, nose
    if a.get('cheeks', True):
        for s in (-1, 1):
            add(f'<ellipse cx="{60 + s * (ex + 6):.1f}" cy="{cy + 11}" rx="5" ry="3" fill="#FF7E6B" opacity=".5" stroke="none"/>')
    nose = a.get('nose', 'button')
    if nose == 'button':
        add(f'<path d="M60 {cy + 5} Q57.5 {cy + 11} 61.5 {cy + 11}" fill="none"/>')
    elif nose == 'big':
        add(f'<ellipse cx="60" cy="{cy + 8}" rx="6.5" ry="5.5" fill="{shade(skin, -.06)}"/>')
    elif nose == 'snout':
        add(f'<ellipse cx="60" cy="{cy + 8}" rx="4" ry="3" fill="{INK}"/>')
    # mouth
    my = cy + ry * .55
    m = a.get('mouth', 'smile')
    if m == 'smile':
        add(f'<path d="M51 {my:.1f} Q60 {my + 7:.1f} 69 {my:.1f}" fill="none"/>')
    elif m == 'grin':
        add(f'<path d="M48 {my - 2:.1f} Q60 {my + 12:.1f} 72 {my - 2:.1f} Z" fill="#fff"/>')
    elif m == 'gap':
        add(f'<path d="M48 {my - 2:.1f} Q60 {my + 12:.1f} 72 {my - 2:.1f} Z" fill="#fff"/><path d="M60 {my - 1:.1f} L60 {my + 4:.1f}" fill="none" stroke-width="2"/>')
    elif m == 'smirk':
        add(f'<path d="M53 {my + 1:.1f} Q61 {my + 4:.1f} 68 {my - 2:.1f}" fill="none"/>')
    elif m == 'o':
        add(f'<ellipse cx="60" cy="{my + 1:.1f}" rx="4" ry="5" fill="#7A2E2E"/>')
    elif m == 'tongue':
        add(f'<path d="M50 {my - 1:.1f} Q60 {my + 8:.1f} 70 {my - 1:.1f}" fill="none"/><path d="M56 {my + 3:.1f} Q56 {my + 11:.1f} 61 {my + 11:.1f} Q66 {my + 11:.1f} 65 {my + 3:.1f} Z" fill="#FF7E9E"/>')
    if fh == 'mustache':
        add(f'<path d="M{60 - 22} {my - 6:.1f} Q{48} {my - 14:.1f} 60 {my - 8:.1f} Q72 {my - 14:.1f} 82 {my - 6:.1f} Q76 {my + 1:.1f} 67 {my - 3:.1f} Q60 {my + 1:.1f} 53 {my - 3:.1f} Q44 {my + 1:.1f} 38 {my - 6:.1f} Z" fill="url(#{i}-hair)"/>')
    if fh == 'curlstache':
        add(f'<path d="M60 {my - 7:.1f} Q50 {my - 11:.1f} 44 {my - 5:.1f} Q40 {my - 1:.1f} 37 {my - 6:.1f} Q40 {my + 2:.1f} 47 {my - 1:.1f} Q54 {my - 3:.1f} 60 {my - 3:.1f} Q66 {my - 3:.1f} 73 {my - 1:.1f} Q80 {my + 2:.1f} 83 {my - 6:.1f} Q80 {my - 1:.1f} 76 {my - 5:.1f} Q70 {my - 11:.1f} 60 {my - 7:.1f} Z" fill="url(#{i}-hair)"/>')
    # --- hats
    h = a.get('hat')
    dk = shade(hat, -.25)
    hats = {
        'visor': f'<path d="M31 50 Q60 30 89 50 L88 41 Q60 22 32 41 Z" fill="{hat}"/><path d="M33 50 Q60 40 87 50 Q79 58 60 57 Q41 58 33 50 Z" fill="{dk}"/>',
        'cap': f'<path d="M31 50 Q31 22 60 21 Q89 22 89 50 Q60 42 31 50 Z" fill="{hat}"/><path d="M34 50 Q60 42 86 50 Q80 60 60 59 Q40 60 34 50 Z" fill="{dk}"/><circle cx="60" cy="21" r="2.5" fill="{dk}"/>',
        'caplogo': f'<path d="M31 50 Q31 22 60 21 Q89 22 89 50 Q60 42 31 50 Z" fill="{hat}"/><circle cx="60" cy="35" r="6.5" fill="#FFFFFF"/><path d="M34 50 Q60 42 86 50 Q80 60 60 59 Q40 60 34 50 Z" fill="{dk}"/><circle cx="60" cy="21" r="2.5" fill="{dk}"/>',
        'capback': f'<path d="M86 44 Q104 40 108 50 Q98 54 88 51 Z" fill="{dk}"/><path d="M31 51 Q31 24 60 23 Q89 24 89 51 Q60 43 31 51 Z" fill="{hat}"/><path d="M52 47 Q60 42 68 47" fill="none"/>',
        'bucket': f'<path d="M34 44 Q35 18 60 17 Q85 18 86 44 Z" fill="{hat}"/><ellipse cx="60" cy="45" rx="34" ry="7" fill="{dk}"/>',
        'beanie': f'<path d="M31 46 Q30 16 60 15 Q90 16 89 46 Z" fill="{hat}"/><path d="M30 48 Q60 42 90 48 L90 38 Q60 32 30 38 Z" fill="{shade(hat, .3)}"/><circle cx="60" cy="13" r="6" fill="{shade(hat, .3)}"/>',
        'cowboy': f'<path d="M40 38 Q40 12 50 14 Q60 20 70 14 Q80 12 80 38 Z" fill="{hat}"/><path d="M41 32 Q60 36 79 32 L79 37 Q60 41 41 37 Z" fill="{dk}"/><path d="M12 38 Q20 30 40 36 Q60 41 80 36 Q100 30 108 38 Q100 50 60 47 Q20 50 12 38 Z" fill="{hat}"/>',
        'sunhat': f'<path d="M38 38 Q40 14 60 14 Q80 14 82 38 Z" fill="{hat}"/><ellipse cx="60" cy="40" rx="47" ry="10" fill="{hat}"/><path d="M39 36 Q60 41 81 36 L81 31 Q60 36 39 31 Z" fill="{dk}"/>',
        'flatcap': f'<path d="M30 46 Q26 24 58 20 Q94 20 92 40 Q88 46 30 46 Z" fill="{hat}"/><path d="M30 46 Q62 52 92 40 Q84 54 60 54 Q38 54 30 46 Z" fill="{dk}"/>',
        'headband': f'<path d="M32 46 Q60 36 88 46 L88 53 Q60 43 32 53 Z" fill="{hat}"/>',
        'tam': f'<path d="M24 38 Q28 16 60 16 Q94 16 96 34 Q82 44 60 42 Q34 44 24 38 Z" fill="{hat}"/><path d="M32 44 Q60 36 88 44 L88 48 Q60 40 32 48 Z" fill="{dk}"/><circle cx="60" cy="14" r="5" fill="#E8574A"/>',
        'tricorn': f'<path d="M16 42 Q28 18 60 14 Q92 18 104 42 Q82 34 60 44 Q38 34 16 42 Z" fill="{hat}"/><path d="M22 40 Q40 32 60 42 Q80 32 98 40" fill="none" stroke="#FFD23F" stroke-width="2.4"/><circle cx="60" cy="27" r="4" fill="#fff"/>',
        'viking': f'<path d="M32 36 Q14 34 10 14 Q22 24 36 28 Z" fill="#F7F1E8"/><path d="M88 36 Q106 34 110 14 Q98 24 84 28 Z" fill="#F7F1E8"/><path d="M30 48 Q30 18 60 17 Q90 18 90 48 Z" fill="#B9BCC8"/><path d="M30 48 Q60 42 90 48 L90 41 Q60 35 30 41 Z" fill="#E3B341"/><path d="M60 18 L60 40" fill="none"/>',
        'crown': f'<path d="M36 40 L36 18 L46 28 L54 12 L60 24 L66 12 L74 28 L84 18 L84 40 Q60 34 36 40 Z" fill="#FFD23F"/><circle cx="60" cy="33" r="3" fill="#E8574A"/>',
        'antenna': f'<path d="M50 34 Q46 22 40 14" fill="none"/><path d="M70 34 Q74 22 80 14" fill="none"/><circle cx="40" cy="13" r="4.5" fill="#FFD23F"/><circle cx="80" cy="13" r="4.5" fill="#FFD23F"/>',
        'chef': f'<circle cx="44" cy="24" r="13" fill="#fff"/><circle cx="60" cy="18" r="15" fill="#fff"/><circle cx="76" cy="24" r="13" fill="#fff"/><path d="M36 44 L36 28 L84 28 L84 44 Q60 38 36 44 Z" fill="#fff"/>',
    }
    if h in hats:
        add(f'<g {F}>{hats[h]}</g>')
    # --- extras on the body
    ex_ = a.get('extra')
    if ex_ == 'jersey':
        num = a.get('number', '7')
        add(f'<path d="M28 {ny + 14} Q30 {ny + 8} 36 {ny + 4}" fill="none" stroke="#fff" stroke-width="4"/><path d="M92 {ny + 14} Q90 {ny + 8} 84 {ny + 4}" fill="none" stroke="#fff" stroke-width="4"/>')
        # Hand-drawn digits (round strokes: ink under white) so the number matches the drawing style.
        D = {'0': 'M0 2 Q0 0 3 0 Q6 0 6 2 L6 8 Q6 10 3 10 Q0 10 0 8 Z', '1': 'M1.5 2 L3.5 0 L3.5 10', '2': 'M0 2 Q1 0 3 0 Q6 0 6 3 Q6 5 0 10 L6 10',
             '3': 'M0 1 Q3 -1 5.5 1 Q6.5 4 3 5 Q6.5 6 5.5 9 Q3 11 0 9', '4': 'M5 10 L5 0 L0 7 L6.5 7', '5': 'M6 0 L1 0 L0.5 4.5 Q4 3 5.8 5.5 Q6.5 9 3 10 Q1 10 0 9',
             '6': 'M5.5 0.5 Q1 1 0.3 6 Q0 10 3 10 Q6 10 6 7 Q6 4.5 3 4.5 Q0.5 4.5 0.3 6.5', '7': 'M0 0 L6 0 L2 10', '8': 'M3 5 Q0 4 0.5 2 Q1 0 3 0 Q5 0 5.5 2 Q6 4 3 5 Q0 6 0 8 Q0.5 10 3 10 Q5.5 10 6 8 Q6 6 3 5 Z',
             '9': 'M5.7 3.5 Q5.5 5.5 3 5.5 Q0 5.5 0 3 Q0 0 3 0 Q6 0 5.8 4 Q5 9 0.5 9.5'}
        w = 9 * len(num) - 2
        for k, ch in enumerate(num):
            tx = 60 - w / 2 + k * 9; ty = ny + 7
            dd = D.get(ch, '')
            add(f'<path transform="translate({tx} {ty})" d="{dd}" fill="none" stroke="{INK}" stroke-width="4.4"/>')
            add(f'<path transform="translate({tx} {ty})" d="{dd}" fill="none" stroke="#fff" stroke-width="2"/>')
    if ex_ == 'bowtie':
        add(f'<path d="M60 {ny + 3} L50 {ny - 2} L50 {ny + 8} Z M60 {ny + 3} L70 {ny - 2} L70 {ny + 8} Z" fill="#E8574A"/>')
    if ex_ == 'pearls':
        add(''.join(f'<circle cx="{x}" cy="{y}" r="2.8" fill="#fff"/>' for x, y in [(46, ny + 3), (53, ny + 7), (60, ny + 8.5), (67, ny + 7), (74, ny + 3)]))
    if ex_ == 'whistle':
        add(f'<path d="M50 {ny} Q56 {ny + 14} 64 {ny + 16}" fill="none" stroke-width="1.6"/><rect x="62" y="{ny + 13}" width="11" height="7" rx="2" fill="#C9C9D6"/>')
    if ex_ == 'medal':
        add(f'<path d="M52 {ny} L60 {ny + 12} L68 {ny}" fill="none" stroke="#3FA9E8" stroke-width="3"/><circle cx="60" cy="{ny + 16}" r="6" fill="#FFD23F"/>')
    if ex_ == 'scarf':
        add(f'<path d="M44 {ny - 2} Q60 {ny + 8} 76 {ny - 2} L78 {ny + 6} Q60 {ny + 16} 42 {ny + 6} Z" fill="#E8574A"/><rect x="64" y="{ny + 8}" width="9" height="18" rx="3" fill="#E8574A"/>')
    if ex_ == 'headphones':
        add(f'<g {F}><path d="M31 54 Q30 20 60 20 Q90 20 89 54" fill="none" stroke-width="4"/></g>')
        add(f'<rect x="{60 - rx - 6}" y="{cy - 6}" width="11" height="18" rx="5" fill="#E8574A"/><rect x="{60 + rx - 5}" y="{cy - 6}" width="11" height="18" rx="5" fill="#E8574A"/>')
    if ex_ == 'helmet':
        add(f'<circle cx="60" cy="{cy - 2}" r="42" fill="#DFF3FF" fill-opacity=".28"/><path d="M34 {cy - 26} Q44 {cy - 36} 56 {cy - 38}" fill="none" stroke="#fff" stroke-width="4" stroke-opacity=".9"/>')
        add(f'<path d="M22 {cy + 36} Q60 {cy + 48} 98 {cy + 36} L98 {cy + 44} Q60 {cy + 56} 22 {cy + 44} Z" fill="#C9C9D6"/>')
    return wrap(i, a, d, o, bg)

def wrap(i, a, d, o, bg):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120" role="img" aria-label="{a["name"]}">'
            f'<defs>{"".join(d)}</defs><circle cx="60" cy="60" r="57" fill="url(#{i}-bg)"/>'
            f'<g clip-path="url(#{i}-clip)" stroke="{INK}" stroke-width="{SW}" stroke-linejoin="round" stroke-linecap="round">{"".join(o)}</g>'
            f'<circle cx="60" cy="60" r="57" fill="none" stroke="{INK}" stroke-width="{SW}"/></svg>')

def robot(a):
    i = a['id']; d = [grad(i, 'bg', a['bg'], .45, -.05), grad(i, 'metal', '#B9C3D6', .4, -.2), f'<clipPath id="{i}-clip"><circle cx="60" cy="60" r="57"/></clipPath>']
    o = ['<path d="M18 124 C22 102 40 96 60 96 C80 96 98 102 102 124 Z" fill="#7C8AA5"/>',
         '<rect x="52" y="84" width="16" height="14" fill="#8C97AD"/>',
         '<path d="M60 26 L60 14" fill="none"/><circle cx="60" cy="12" r="5" fill="#FF5A4E"/>',
         '<rect x="26" y="52" width="8" height="18" rx="3" fill="#8C97AD"/><rect x="86" y="52" width="8" height="18" rx="3" fill="#8C97AD"/>',
         f'<rect x="32" y="26" width="56" height="60" rx="16" fill="url(#{i}-metal)"/>',
         '<rect x="40" y="44" width="40" height="18" rx="9" fill="#2B2A33"/>',
         '<circle cx="51" cy="53" r="4.5" fill="#7CF5E0" stroke="none"/><circle cx="69" cy="53" r="4.5" fill="#7CF5E0" stroke="none"/>',
         '<rect x="46" y="70" width="28" height="8" rx="3" fill="#fff"/><path d="M53 70 L53 78 M60 70 L60 78 M67 70 L67 78" fill="none" stroke-width="1.6"/>']
    return wrap(i, a, d, o, a['bg'])

def dog(a):
    i = a['id']; fur = '#E0A86A'; d = [grad(i, 'bg', a['bg'], .45, -.05), grad(i, 'fur', fur), f'<clipPath id="{i}-clip"><circle cx="60" cy="60" r="57"/></clipPath>']
    o = ['<path d="M18 124 C22 102 40 94 60 94 C80 94 98 102 102 124 Z" fill="#3FA9E8"/>',
         '<path d="M50 95 L60 106 L70 95" fill="#F7F1E8"/>',
         f'<ellipse cx="60" cy="60" rx="30" ry="29" fill="url(#{i}-fur)"/>',
         '<path d="M32 40 Q16 44 20 76 Q30 72 36 56 Z" fill="#8A5A3A"/><path d="M88 40 Q104 44 100 76 Q90 72 84 56 Z" fill="#8A5A3A"/>',
         '<ellipse cx="60" cy="74" rx="16" ry="12" fill="#F7E3C8"/>',
         '<circle cx="49" cy="58" r="3.6" fill="#2B2A33" stroke="none"/><circle cx="71" cy="58" r="3.6" fill="#2B2A33" stroke="none"/>',
         '<circle cx="50.2" cy="56.8" r="1.2" fill="#fff" stroke="none"/><circle cx="72.2" cy="56.8" r="1.2" fill="#fff" stroke="none"/>',
         '<ellipse cx="60" cy="68" rx="6" ry="4.5" fill="#2B2A33"/>',
         '<path d="M52 76 Q56 80 60 76 Q64 80 68 76" fill="none"/>',
         '<path d="M57 79 Q57 88 61 88 Q65 88 64 79 Z" fill="#FF7E9E"/>',
         '<path d="M30 40 Q60 22 90 40 L89 33 Q60 16 31 33 Z" fill="#5CB83A"/><path d="M32 40 Q60 31 88 40 Q80 48 60 47 Q40 48 32 40 Z" fill="#3F8C24"/>']
    return wrap(i, a, d, o, a['bg'])

# shelf: free | badge:<Badge> | shop
CAST = [
  # starters
  dict(id='moe', name='Big Moe', bio='Swings for the next county.', shelf='free', head='wide', build='wide', skin='tan', hair='curly', hairColor='#5A3A26', hat='visor', hatColor='#E8574A', facial='mustache', nose='big', chin=True, shirt='#E8574A', bg='#FFC85C'),
  dict(id='twig', name='Twig', bio='Measures every putt twice.', shelf='free', head='long', build='narrow', skin='porcelain', hat='bucket', hatColor='#7CC46B', glasses='round', mouth='smirk', cheeks=False, shirt='#B9A6F2', bg='#8FD3FF'),
  dict(id='pearl', name='Granny Pearl', bio='Fifty years, zero three-putts.', shelf='free', skin='peach', hair='granny', hairColor='#E4E4EC', glasses='cateye', extra='pearls', collar='crew', shirt='#8F80E6', bg='#FFA9C8'),
  dict(id='rook', name='Rook', bio='First round ever. Loving it.', shelf='free', skin='brown', hat='capback', hatColor='#FF8A3D', mouth='gap', collar='crew', shirt='#5DA9F5', bg='#9BDB78'),
  dict(id='sunny', name='Sunny', bio='Up at dawn, birdie by nine.', shelf='free', skin='olive', hair='ponytail', hat='headband', hatColor='#FFFFFF', brows=True, shirt='#2FB7A6', collar='crew', bg='#FFA585'),
  dict(id='dot', name='Dot', bio='Tiny, fierce, always smiling.', shelf='free', skin='deep', hair='pigtails', hairColor='#2A1D17', eyes='happy', mouth='grin', collar='crew', shirt='#FFD23F', bg='#B9A6F2'),
  dict(id='ricky', name='Ricky', bio='Football in the fall, birdies all winter.', shelf='free', skin='porcelain', hair='capfringe', hairColor='#F2C94C', hat='caplogo', hatColor='#E03A3A', eyes='color', eyeColor='#3F8FE0', mouth='grin', collar='crew', extra='jersey', number='46', shirt='#E03A3A', bg='#8FD3FF'),
  # earned with badges
  dict(id='slick', name='Slick', bio='Never seen without shades.', shelf='badge:Ace', skin='tan', hair='pompadour', hairColor='#2A1D17', glasses='shades', mouth='smirk', collar='suit', shirt='#2B2A33', bg='#FFD23F'),
  dict(id='tank', name='Tank', bio='Drains them from the next zip code.', shelf='badge:Long Bomb', head='wide', build='wide', skin='peach', facial='beard', mouth='grin', hairColor='#8A4B2A', hat='beanie', hatColor='#3FA9E8', shirt='#5A6B8C', collar='crew', bg='#FFB443'),
  dict(id='pippa', name='Pippa', bio='Aims at the flag. Hits it.', shelf='badge:Flag Hit', skin='porcelain', hair='braids', hairColor='#C9632F', hat='visor', hatColor='#F2559A', shirt='#FFFFFF', bg='#9BDB78'),
  dict(id='coach', name='Coach', bio='Tweet! Chin up, follow through.', shelf='badge:Chip-in', head='wide', skin='tan', hat='cap', hatColor='#2B5FA8', facial='mustache', hairColor='#6B6B73', extra='whistle', collar='crew', shirt='#E8574A', bg='#8FD3FF'),
  dict(id='robin', name='Robin', bio='Collects birdies. Literally.', shelf='badge:Birdie', skin='brown', hair='long', hairColor='#2A1D17', hat='sunhat', hatColor='#FF8A3D', eyes='happy', mouth='smile', shirt='#5CB83A', bg='#FFE48F'),
  dict(id='ace', name='Captain Kay', bio='Flies high, lands soft.', shelf='badge:Eagle', skin='olive', hair='short', hairColor='#2A1D17', hat='flatcap', hatColor='#8A6A4A', glasses='shades', mouth='smile', extra='scarf', shirt='#5A6B8C', bg='#8FD3FF'),
  dict(id='doc', name='Doc', bio='Studies the greens like X-rays.', shelf='badge:Under Par', head='long', skin='deep', hair='bald', glasses='round', mouth='smile', facial='goatee', hairColor='#E4E4EC', extra='bowtie', collar='suit', shirt='#FFFFFF', bg='#7FE0D0'),
  dict(id='nate', name='Neat Nate', bio='Tucks his shirt. Tucks his putts.', shelf='badge:Clean Card', skin='peach', hair='sidepart', hairColor='#D9A441', collar='polo', shirt='#FFB3C8', bg='#C7E7FF'),
  dict(id='dart', name='Dart', bio='Straight at it, every time.', shelf='badge:Dart', skin='tan', hair='short', hairColor='#3B2A22', hat='cap', hatColor='#2FB7A6', facial='goatee', brows=True, mouth='smirk', shirt='#2B2A33', collar='crew', bg='#FF9EC0'),
  dict(id='rae', name='Rookie Rae', bio='Nine holes down, a lifetime to go.', shelf='badge:First Nine', skin='porcelain', hair='ponytail', hairColor='#E3B341', hat='cap', hatColor='#E8574A', eyes='happy', mouth='grin', shirt='#3FA9E8', bg='#FFE48F'),
  dict(id='pops', name='Pops', bio='Here every day. Has a bench.', shelf='badge:Regular', head='wide', skin='peach', hair='tufts', hairColor='#E4E4EC', facial='mustache', nose='big', collar='crew', shirt='#7CC46B', bg='#FFC85C'),
  dict(id='spike', name='Spike', bio='Hits balls until the sun goes down.', shelf='badge:Grinder', skin='olive', hair='mohawk', hairColor='#F2559A', mouth='tongue', collar='crew', shirt='#2B2A33', bg='#B9A6F2'),
  dict(id='jet', name='Jet', bio='Has played every world twice.', shelf='badge:World Tour', skin='brown', hair='short', hairColor='#2A1D17', extra='headphones', mouth='smile', collar='crew', shirt='#FFD23F', bg='#7FE0D0'),
  dict(id='dawn', name='Dawn', bio='First tee time, every day.', shelf='badge:3-day streak', skin='deep', hair='short', hairColor='#2A1D17', hat='headband', hatColor='#FF8A3D', eyes='happy', mouth='smile', shirt='#FFE48F', collar='crew', bg='#FFA585'),
  dict(id='tex', name='Tex', bio='Seven days straight, partner.', shelf='badge:7-day streak', head='long', skin='tan', hat='cowboy', hatColor='#A8673F', facial='curlstache', hairColor='#3B2A22', shirt='#3FA9E8', bg='#FFE48F'),
  dict(id='legend', name='The Legend', bio='Thirty days. They sing songs about it.', shelf='badge:30-day streak', head='wide', skin='peach', facial='longbeard', hairColor='#F2F2F6', hat='tam', hatColor='#4B6BD9', eyes='happy', mouth='grin', shirt='#E8574A', bg='#FFD23F'),
  # shop (premium)
  dict(id='astro', name='Astro', bio='Low gravity, long drives.', shelf='shop', skin='porcelain', hair='short', extra='helmet', eyes='big', mouth='o', collar='crew', shirt='#F7F1E8', bg='#4B6BD9'),
  dict(id='robo', name='Robo-7', bio='Calculates every putt. Still misses.', shelf='shop', kind='robot', bg='#7FE0D0'),
  dict(id='pirate', name='Cap’n Hook', bio='Arr, fore!', shelf='shop', head='wide', skin='tan', hat='tricorn', hatColor='#2B2A33', glasses='patch', facial='beard', hairColor='#2A1D17', mouth='grin', shirt='#F7F1E8', collar='crew', bg='#FF8F6B'),
  dict(id='viking', name='Olaf', bio='Plunders the par fives.', shelf='shop', head='wide', build='wide', skin='peach', hat='viking', facial='longbeard', hairColor='#E3923A', mouth='grin', shirt='#8A5A3A', collar='crew', bg='#8FD3FF'),
  dict(id='disco', name='Disco Dee', bio='Stayin’ under par.', shelf='shop', skin='brown', hair='afro', hairColor='#2A1D17', glasses='star', mouth='grin', collar='suit', shirt='#B9A6F2', bg='#FF9EC0'),
  dict(id='zorp', name='Zorp', bio='Came a long way for this round.', shelf='shop', skin='green', hat='antenna', eyes='big', mouth='smile', noEars=True, cheeks=False, collar='crew', shirt='#B9A6F2', bg='#2B2A55'),
  dict(id='bogey', name='Bogey', bio='Good boy. Fetches every ball.', shelf='shop', kind='dog', bg='#FFE48F'),
  dict(id='chef', name='Chef Remi', bio='Cooks up birdies.', shelf='shop', head='round', skin='porcelain', hat='chef', facial='curlstache', hairColor='#2A1D17', mouth='smile', collar='suit', shirt='#FFFFFF', bg='#FFA585'),
  dict(id='queen', name='Queenie', bio='Royalty on the greens.', shelf='badge:Champ', skin='olive', hair='long', hairColor='#6B3A1E', hat='crown', eyes='happy', mouth='smile', extra='pearls', collar='crew', shirt='#8F80E6', bg='#FFC85C'),
]

def render(a):
    k = a.get('kind')
    return robot(a) if k == 'robot' else dog(a) if k == 'dog' else avatar(a)

if __name__ == '__main__':
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    meta = []
    for a in CAST:
        open(os.path.join(out, a['id'] + '.svg'), 'w').write(render(a))
        meta.append({k: a[k] for k in ('id', 'name', 'bio', 'shelf')})
    json.dump(meta, open(os.path.join(out, 'cast.json'), 'w'), indent=1, ensure_ascii=False)
    print(len(CAST), 'avatars')
