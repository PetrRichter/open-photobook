// The icon "Open Bloom": an open book whose glass pages rise like petals. bloom(size, dark) gives an SVG string.
// Every page is a real curved sheet in space, hinged at the spine and caught at one moment of its turn,
// then seen through a camera. Colour is thinnest at the spine, so the light comes from there.
(() => {
  let count = 0;
  const RAD = Math.PI / 180, F = v => v.toFixed(1), mix = (a, b, t) => a + (b - a) * t;
  // the macOS tile
  const squircle = (() => {
    const c = [[1.52866, 0], [1.08849, 0], [.86841, 0], [.63149, .07491], [.37282, .16906], [.16906, .37282], [.07491, .63149], [0, .86841], [0, 1.08849], [0, 1.52866]].map(p => p.map(v => 412 - v * 188));
    const corner = (sx, sy, flip) => { const q = (flip ? [...c].reverse() : c).map(([x, y]) => `${F(sx * x)} ${F(sy * y)}`); return `${q[0]}C${q.slice(1).join(' ')}`; };
    return `M${corner(1, -1)}L${corner(1, 1, 1)}L${corner(-1, 1)}L${corner(-1, -1, 1)}Z`;
  })();

  // The camera turns by yaw around the upright axis, looks down by el, stands d page widths away.
  function see([x, y, z], { yaw, el, d, zoom, ox, oy }) {
    const X = x * Math.cos(yaw * RAD) - y * Math.sin(yaw * RAD), Y = x * Math.sin(yaw * RAD) + y * Math.cos(yaw * RAD);
    const up = z * Math.cos(el * RAD) + Y * Math.sin(el * RAD), k = zoom * d / (d + Y * Math.cos(el * RAD) - z * Math.sin(el * RAD));
    return [X * k + ox, oy - up * k];
  }
  // A page one unit wide and h high. It leaves the spine at angle a and has bent to angle b at its free edge (0 = flat right, 180 = flat left).
  function page({ a, b, bend }, { h, r, cam }) {
    const N = 48, at = [[0, 0]];
    for (let i = 0; i < N; i++) { const t = mix(a, b, 1 - (1 - (i + .5) / N) ** bend) * RAD; at.push([at[i][0] + Math.cos(t) / N, at[i][1] + Math.sin(t) / N]); }
    const point = (s, y) => { const i = Math.min(N - 1, Math.floor(s * N)), f = s * N - i; return see([mix(at[i][0], at[i + 1][0], f), y - h / 2, mix(at[i][1], at[i + 1][1], f)], cam); };
    const edge = [];
    for (let i = 0; i < 24; i++) edge.push([i / 24 * (1 - r), 0]);
    for (let i = 0; i <= 10; i++) edge.push([1 - r + r * Math.sin(i * 9 * RAD), r - r * Math.cos(i * 9 * RAD)]);
    const all = [...edge, ...edge.map(([s, y]) => [s, h - y]).reverse()];
    return { d: `M${all.map(p => point(...p).map(F).join(' ')).join('L')}Z`, from: point(0, h / 2), to: point(1, h / 2) };
  }

  // `open` from 0, closed and seen from its edge, to 1; without the tile there is only the book
  function draw(pixels, dark, size, open = 1, tile = true) {
    const k = 'c' + count++, small = size <= 32, u = n => `url(#${k}${n})`;
    const g = { ...bloom.big, ...(small && bloom.small), ...(size <= 16 && bloom.tiny) };
    const sheets = g.pages.map((p, i) => ({ ...page(turned(p, i, g.pages.length, open), g), c: dark && p.c[2] || p.c[1], root: p.c[0] }));
    const line = (id, s, stops) => `<linearGradient id="${k}${id}" gradientUnits="userSpaceOnUse" x1="${F(s.from[0])}" y1="${F(s.from[1])}" x2="${F(s.to[0])}" y2="${F(s.to[1])}">${stops.map(([o, c, a]) => `<stop offset="${o}" stop-color="${c}" stop-opacity="${a}"/>`).join('')}</linearGradient>`;
    const thin = small ? .62 : dark ? .3 : .2, full = small ? .95 : dark ? .92 : .88;
    const top = see([0, g.h / 2, 0], g.cam), foot = see([0, -g.h / 2, 0], g.cam);
    return `<svg xmlns="http://www.w3.org/2000/svg" class="icon" width="${pixels}" height="${pixels}" viewBox="-512 -512 1024 1024" role="img" aria-label="Open Photobook icon">
<defs><linearGradient id="${k}b" x2="0" y2="1"><stop stop-color="${dark ? '#2a303b' : '#ffffff'}"/><stop offset="1" stop-color="${dark ? '#080a0f' : '#e3e9f1'}"/></linearGradient>
${sheets.map((s, i) => line('p' + i, s, [[0, s.root, thin], [.5, s.root, mix(thin, full, .6)], [.95, s.c, full]]) + (small ? '' : line('e' + i, s, [[0, '#fff', .95], [.5, '#fff', dark ? .3 : .55], [1, '#fff', .9]]))).join('\n')}
<clipPath id="${k}q"><path d="${squircle}"/></clipPath>
<filter id="${k}f" x="-40%" y="-40%" width="180%" height="190%"><feGaussianBlur stdDeviation="26"/></filter>
<filter id="${k}w" filterUnits="userSpaceOnUse" x="-512" y="-512" width="1024" height="1024"><feGaussianBlur stdDeviation="16"/></filter></defs>
${small || !tile ? '' : `<path d="${squircle}" transform="translate(0 14)" opacity=".28" filter="${u('f')}"/>`}
${tile ? `<path d="${squircle}" fill="${u('b')}"/>` : ''}
<g clip-path="${u('q')}">${small ? '' : `<g transform="translate(0 40)" opacity="${dark ? .4 : .3}" filter="${u('f')}">${[0, sheets.length - 1].map(i => `<path d="${sheets[i].d}" fill="${sheets[i].c}"/>`).join('')}</g>`}
<g class="petals" style="isolation:isolate">${g.order.map(i => `<path d="${sheets[i].d}" fill="${u('p' + i)}" class="petal" style="mix-blend-mode:${dark ? 'screen' : 'multiply'}"/>${small ? '' : `<path d="${sheets[i].d}" fill="none" stroke="${u('e' + i)}" stroke-width="4.5" stroke-linejoin="round"/>`}`).join('')}</g>
${small ? '' : `<path d="M${top.map(F)}L${foot.map(F)}" stroke="#fff" stroke-width="26" stroke-linecap="round" opacity="${dark ? .55 : .8}" filter="${u('w')}"/>`}</g>
${small || !tile ? '' : `<path d="${squircle}" fill="none" stroke="#fff" stroke-opacity="${dark ? .2 : .9}" stroke-width="5"/>`}</svg>`;
  }

  // The outer pages fall open first, the others follow.
  function turned(p, i, n, open) {
    if (open >= 1) return p;
    const m = (n - 1) / 2, late = .35 * (1 - Math.abs(i - m) / m), x = Math.min(1, Math.max(0, (open - late) / (1 - .35))), t = 1 - (1 - x) ** 3;
    return { ...p, a: mix(90, p.a, t), b: mix(90, p.b, t) };
  }

  // [near the spine, at the free edge]: every page starts in its neighbour's colour
  const SUN = ['#ff5f96', '#ffc42e', '#ffd766'], CORAL = ['#ff64b0', '#ff6f61'], ROSE = ['#d27cf5', '#f4489a'], VIOLET = ['#7c9bff', '#9a5cf7'], BLUE = ['#25b4f5', '#3280ff'], TEAL = ['#3f9dff', '#12c8b4'];
  const pages = (...list) => list.map(([c, a, b]) => ({ c, a, b, bend: 1.8 }));

  // Seen from the front: three pages settle to each side, like a flower that opens.
  const bloom = {
    big: {
      pages: pages([SUN, 124, 188], [CORAL, 112, 157], [ROSE, 98, 126], [VIOLET, 82, 54], [BLUE, 68, 23], [TEAL, 56, -8]),
      order: [0, 5, 1, 4, 2, 3], h: 1.4, r: .25, cam: { yaw: 0, el: 46, d: 3, zoom: 300, ox: 0, oy: 92 },
    },
    small: { pages: pages([SUN, 124, 188], [ROSE, 104, 130], [BLUE, 76, 50], [TEAL, 56, -8]), order: [0, 3, 1, 2], r: .2, cam: { yaw: 0, el: 52, d: 3, zoom: 330, ox: 0, oy: 80 } },
    tiny: { pages: pages([SUN, 124, 188], [ROSE, 106, 136], [BLUE, 74, 44], [TEAL, 56, -8]), r: .12, cam: { yaw: 0, el: 56, d: 3, zoom: 345, ox: 0, oy: 70 } },
  };
  const icon = (size, dark) => draw(size, dark, size);
  // The drawing for a small size, as large as wanted: detail is for the size it will be seen at.
  icon.at = (pixels, seenAt, dark) => draw(pixels, dark, seenAt);
  icon.opening = (pixels, dark, open) => draw(pixels, dark, pixels, open, false);
  // One colour: where pages cross it is denser.
  icon.mark = () => { const g = { ...bloom.big, ...bloom.small }; return g.order.map(i => `<path opacity=".5" d="${page(g.pages[i], g).d}"/>`).join(''); };
  globalThis.bloom = icon;
})();
