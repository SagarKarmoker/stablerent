import { useEffect, useRef } from 'react';

type V3 = [number, number, number];

/** Dependency-free 3D: rotating icosahedron + particle sphere, perspective-projected
 *  onto a 2D canvas in the measured lavender palette (#978EFF / #9391FE / #847AFF).
 *  Pointer movement adds parallax velocity; respects prefers-reduced-motion. */
export default function Hero3D() {
  const ref = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const canvas = ref.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    const parent = canvas.parentElement;
    let raf = 0;
    let w = 0;
    let h = 0;
    let destroyed = false;

    // Icosahedron vertices + edges (edge = pairs at the minimum pairwise distance)
    const t = (1 + Math.sqrt(5)) / 2;
    const raw: V3[] = [
      [-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0],
      [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t],
      [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1],
    ];
    const norm = (v: V3, s: number): V3 => {
      const l = Math.hypot(v[0], v[1], v[2]) || 1;
      return [(v[0] / l) * s, (v[1] / l) * s, (v[2] / l) * s];
    };
    const verts = raw.map((v) => norm(v, 1));
    const minD = Math.min(...verts.flatMap((a, i) => verts.slice(i + 1).map((b) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]))));
    const edges: [number, number][] = [];
    verts.forEach((a, i) => verts.forEach((b, j) => {
      if (j > i && Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]) < minD * 1.05) edges.push([i, j]);
    }));

    // Particle sphere (deterministic pseudo-random points on a shell)
    const particles: V3[] = [];
    let seed = 42;
    const rnd = () => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed / 4294967296; };
    for (let i = 0; i < 110; i++) {
      const u = rnd() * 2 - 1;
      const phi = rnd() * Math.PI * 2;
      const r = Math.sqrt(1 - u * u);
      particles.push(norm([r * Math.cos(phi), u, r * Math.sin(phi)], 1.55 + rnd() * 0.9));
    }

    let rotX = 0.4;
    let rotY = 0;
    let velY = 0.0035;
    let velX = 0.0012;
    const target = { x: 0, y: 0 };

    const onPointer = (e: PointerEvent) => {
      if (!parent) return;
      const rect = parent.getBoundingClientRect();
      target.x = ((e.clientY - rect.top) / Math.max(rect.height, 1) - 0.5) * 0.9;
      target.y = ((e.clientX - rect.left) / Math.max(rect.width, 1) - 0.5) * 1.4;
    };
    window.addEventListener('pointermove', onPointer, { passive: true });

    const resize = () => {
      if (!parent) return;
      const rect = parent.getBoundingClientRect();
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      w = rect.width;
      h = rect.height;
      canvas.width = Math.max(1, Math.round(w * dpr));
      canvas.height = Math.max(1, Math.round(h * dpr));
      canvas.style.width = `${w}px`;
      canvas.style.height = `${h}px`;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    };
    const ro = new ResizeObserver(resize);
    if (parent) ro.observe(parent);
    resize();

    const rotate = ([x, y, z]: V3, ax: number, ay: number): V3 => {
      const cy = Math.cos(ay); const sy = Math.sin(ay);
      const cx = Math.cos(ax); const sx = Math.sin(ax);
      const x1 = x * cy + z * sy;
      const z1 = -x * sy + z * cy;
      const y2 = y * cx - z1 * sx;
      const z2 = y * sx + z1 * cx;
      return [x1, y2, z2];
    };

    const draw = () => {
      if (destroyed || w === 0) return;
      rotY += velY + target.y * 0.004;
      rotX += velX + (target.x - rotX) * 0.02;
      velY += ((0.0035 + target.y * 0.01) - velY) * 0.03;

      ctx.clearRect(0, 0, w, h);
      const wide = w > 900;
      const cx = wide ? w * 0.74 : w / 2; // sit beside the centered headline on desktop
      const cy = wide ? h / 2 : h * 0.74; // mobile: low behind the CTA buttons, clear of the copy
      const scale = wide ? h * 0.52 : Math.min(w, h) * 0.3;
      const focal = 3.2;
      const project = (v: V3): [number, number, number] => {
        const s = focal / (focal - v[2]);
        return [cx + v[0] * scale * s, cy + v[1] * scale * s, s];
      };

      // particles first (behind)
      for (const p of particles) {
        const [x, y, s] = project(rotate(p, rotX * 0.6, rotY * 0.6));
        const a = 0.12 + (s - 0.75) * 0.35;
        ctx.fillStyle = `rgba(98, 88, 230, ${Math.max(0.05, Math.min(0.55, a))})`;
        ctx.beginPath();
        ctx.arc(x, y, Math.max(0.6, 1.4 * s), 0, Math.PI * 2);
        ctx.fill();
      }

      // icosahedron edges, depth-shaded
      const proj = verts.map((v) => project(rotate(v, rotX, rotY)));
      ctx.lineWidth = 1.1;
      for (const [i, j] of edges) {
        const depth = (proj[i][2] + proj[j][2]) / 2;
        const alpha = Math.max(0.1, Math.min(0.38, (depth - 0.72) * 0.85)); // capped so linework never strikes through copy (audit P0-4)
        ctx.strokeStyle = `rgba(84, 74, 230, ${alpha})`;
        ctx.beginPath();
        ctx.moveTo(proj[i][0], proj[i][1]);
        ctx.lineTo(proj[j][0], proj[j][1]);
        ctx.stroke();
      }
      // vertices
      for (const [x, y, s] of proj) {
        ctx.fillStyle = `rgba(66, 56, 214, ${Math.max(0.15, Math.min(0.8, (s - 0.7) * 1.1))})`;
        ctx.beginPath();
        ctx.arc(x, y, Math.max(1, 2.2 * s), 0, Math.PI * 2);
        ctx.fill();
      }
    };

    const loop = () => { draw(); raf = requestAnimationFrame(loop); };
    if (reduced) {
      draw(); // single static frame
    } else {
      raf = requestAnimationFrame(loop);
    }

    return () => {
      destroyed = true;
      cancelAnimationFrame(raf);
      ro.disconnect();
      window.removeEventListener('pointermove', onPointer);
    };
  }, []);

  return <canvas ref={ref} className="hero3d" aria-hidden="true" />;
}
