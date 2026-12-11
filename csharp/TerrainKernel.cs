using System;
using Godot;

// Terrain height and line-of-sight rays for the two-site/Fronts maps (shared/two_site_map.gd loads it per map).
// Matches the GDScript this replaced to within the last bits of sin/pow (.NET links another maths library): Vector2 maths is single precision, while anything
// GDScript did on a lone float or a vector component is double. Keep the casts where they are.
public partial class TerrainKernel : RefCounted
{
    private const int Sides = 48;
    private const int Ravine = 255;

    private float _unit;
    private double _unitExact;
    private Vector2 _translation;
    private Rect2[] _boxes;
    private Vector2[] _polys; // Sides vertices per mountain.
    private Vector2[] _centres, _radii;
    private double[] _extents; // cx, cy, rx, ry in layout metres, four per mountain.
    private Vector2[] _hills; // Centre, radii pairs.
    private float[] _grid; // Fronts height grid; empty on the other map.
    private int _width, _height;
    private float _cell;
    private byte[] _kinds; // Fronts ground kind per grid cell (Ravine marks a ravine); empty on the other map.

    public void Load(double metresPerUnit, Vector2 translation, Vector2[] boxes, Vector2[] polys, Vector2[] centres,
        Vector2[] radii, double[] extents, Vector2[] hills, float[] grid, Vector2I gridSize, double cellMetres, byte[] kinds)
    {
        _unitExact = metresPerUnit;
        _unit = (float)metresPerUnit;
        _translation = translation;
        _boxes = new Rect2[boxes.Length / 2];
        for (int i = 0; i < _boxes.Length; i++) _boxes[i] = new Rect2(boxes[i * 2], boxes[i * 2 + 1]);
        _polys = polys;
        _centres = centres;
        _radii = radii;
        _extents = extents;
        _hills = hills;
        _grid = grid;
        _width = gridSize.X;
        _height = gridSize.Y;
        _cell = (float)cellMetres;
        _kinds = kinds;
    }

    // two_site_map.gd::kind_at: 1 Mountain, 2 River (a Fronts ravine), 0 neither.
    public int KindAt(Vector2 at)
    {
        for (int i = 0; i < _boxes.Length; i++)
            if (_boxes[i].HasPoint(at) && MountainEdge(i, at) >= 0.0) return 1;
        if (_kinds.Length == 0) return 0;
        Vector2 cell = (at * _unit / _cell).Floor();
        if (cell.X < 0 || cell.Y < 0 || cell.X >= _width || cell.Y >= _height) return 0;
        return _kinds[(int)cell.Y * _width + (int)cell.X] == Ravine ? 2 : 0;
    }

    // KindAt at every cell centre of a step-sized grid, row by row: one call instead of one per cell for route searches.
    public byte[] KindGrid(Vector2I origin, Vector2I size, float step)
    {
        var kinds = new byte[size.X * size.Y];
        int i = 0;
        for (int y = origin.Y; y < origin.Y + size.Y; y++)
            for (int x = origin.X; x < origin.X + size.X; x++)
                kinds[i++] = (byte)KindAt((new Vector2(x, y) + new Vector2(0.5f, 0.5f)) * step);
        return kinds;
    }

    // battlefield.gd road_drivable's samples, in order: key x, key y, kind for each sample that is not open ground
    // (a repeat of the previous triple is dropped). Same lerp and step count as the GDScript loop.
    public int[] SegmentKinds(Vector2 start, Vector2 end, double sample, double fine, int fineBase)
    {
        int steps = Math.Max(1, (int)Math.Ceiling(start.DistanceTo(end) / sample));
        var hits = new System.Collections.Generic.List<int>();
        for (int i = 0; i <= steps; i++)
        {
            Vector2 point = start.Lerp(end, (float)((double)i / steps));
            int kind = KindAt(point);
            if (kind == 0) continue;
            int x = (int)Math.Floor(point.X / fine) + fineBase, y = (int)Math.Floor(point.Y / fine);
            int n = hits.Count;
            if (n > 0 && hits[n - 3] == x && hits[n - 2] == y && hits[n - 1] == kind) continue;
            hits.Add(x); hits.Add(y); hits.Add(kind);
        }
        return hits.ToArray();
    }

    // Runtime rendered metres, already translated; output height is metres.
    public double HeightAt(Vector2 metres)
    {
        Vector2 at = metres / _unit;
        double relief = _grid.Length > 0 ? GridSample(metres) : HillStrength(at) * 15.0;
        for (int i = 0; i < _boxes.Length; i++)
        {
            if (!_boxes[i].HasPoint(at)) continue;
            double edge = MountainEdge(i, at);
            if (edge < 0.0) continue;
            double cx = _extents[i * 4], cy = _extents[i * 4 + 1], rx = _extents[i * 4 + 2], ry = _extents[i * 4 + 3];
            Vector2 lm = metres - _translation;
            double sx = Math.Abs(lm.X - 1415.0);
            double sy = Math.Abs(lm.Y - 1750.0);
            double outX = (lm.X - cx) * (cx >= 1415.0 ? 1.0 : -1.0);
            double outY = (lm.Y - cy) * (cy >= 1750.0 ? 1.0 : -1.0);
            if (rx > 400.0)
            {
                // Sharp E-W arête spine with ribbed lateral spurs and serrated peaks (no flat plateau).
                double spineY = 18.0 * Math.Sin(sx * 0.011 + sy * 0.003);
                double spine = Math.Abs(outY - spineY);
                double wall = Math.Pow(Math.Clamp(edge / 112.0, 0.0, 1.0), 0.80);
                double peak = 1.0 - 0.36 * Math.Clamp(spine / Math.Max(ry, 1.0), 0.0, 1.0);
                double spurs = 1.0 + 0.20 * (0.55 - Math.Abs(Math.Sin(sx * 0.028 + outY * 0.013))) * Math.Clamp(edge / 32.0, 0.0, 1.0);
                double crags = 92.0 + 22.0 * (1.0 - Math.Abs(Math.Sin(sx * 0.013 + 0.4))) + 9.0 * (0.5 - Math.Abs(Math.Sin(sx * 0.047 + sy * 0.031)));
                relief = Math.Max(relief, wall * peak * spurs * crags);
            }
            else
            {
                double crag = new Vector2((float)((outX - 14.0) * 0.75), (float)(outY + 10.0 * Math.Sin(sx * 0.03))).Length();
                double wall = Math.Pow(Math.Clamp(edge / 70.0, 0.0, 1.0), 0.84);
                double peak = 1.0 - 0.40 * Math.Clamp(crag / 120.0, 0.0, 1.0);
                double spurs = 1.0 + 0.20 * (0.55 - Math.Abs(Math.Sin(sx * 0.041 - sy * 0.037))) * Math.Clamp(edge / 20.0, 0.0, 1.0);
                relief = Math.Max(relief, wall * peak * spurs * 76.0);
            }
        }
        return relief;
    }

    // One underlay disc in one call: local vertices lying on the ground around `at`, in the
    // same float steps as the GDScript loop in world/unit_underlay.gd.
    public Vector3[] Drape(Vector2 at, Vector2[] points, double radius, double baseHeight)
    {
        var vertices = new Vector3[points.Length];
        for (int i = 0; i < points.Length; i++)
        {
            Vector2 offset = points[i] * (float)radius;
            vertices[i] = new Vector3(offset.X, (float)(HeightAt(at + offset) - baseHeight + 0.35), offset.Y);
        }
        return vertices;
    }

    // Terrain only, eye height 1.7 m at both ends, sampled every 5 m. Map units.
    public bool ClearRay(Vector2 start, Vector2 target)
    {
        double a = HeightAt(start * _unit) + 1.7;
        double b = HeightAt(target * _unit) + 1.7;
        int steps = Math.Max(1, (int)Math.Ceiling(start.DistanceTo(target) * _unitExact / 5.0));
        for (int i = 1; i < steps; i++)
        {
            double fraction = (double)i / steps;
            if (HeightAt(start.Lerp(target, (float)fraction) * _unit) > Lerp(a, b, fraction)) return false;
        }
        return true;
    }

    private static double Lerp(double from, double to, double weight) => from + (to - from) * weight;

    // Bilinear sample of the Fronts grid at runtime metres.
    private double GridSample(Vector2 metres)
    {
        Vector2 at = metres / _cell - new Vector2(0.5f, 0.5f);
        int x0 = Math.Clamp((int)Math.Floor(at.X), 0, _width - 1);
        int y0 = Math.Clamp((int)Math.Floor(at.Y), 0, _height - 1);
        int x1 = Math.Min(x0 + 1, _width - 1);
        int y1 = Math.Min(y0 + 1, _height - 1);
        Vector2 t = (at - new Vector2(x0, y0)).Clamp(Vector2.Zero, Vector2.One);
        int row0 = y0 * _width, row1 = y1 * _width;
        return Lerp(Lerp(_grid[row0 + x0], _grid[row0 + x1], t.X), Lerp(_grid[row1 + x0], _grid[row1 + x1], t.X), t.Y);
    }

    // Same shape as two_site_map.gd::hill_strength, which still decides hill cover.
    private double HillStrength(Vector2 at)
    {
        double best = 0.0;
        for (int i = 0; i < _hills.Length; i += 2)
        {
            Vector2 offset = (at - _hills[i]) / _hills[i + 1];
            double ax = Math.Abs(offset.X);
            double ay = Math.Abs(offset.Y);
            double lobe = 1.0 - 0.13 * Math.Abs(Math.Sin((ax * 2.3 - ay * 1.9) * Math.PI)) - 0.06 * Math.Abs(Math.Sin((ax + ay * 2.7) * Math.PI));
            double r = offset.Length() / lobe;
            if (r >= 1.0) continue;
            double spine = new Vector2((float)(ax * 1.18), (float)(Math.Max(0.0, ay - 0.36) / 0.64)).Length();
            double spur = 1.0 + 0.14 * (0.5 - Math.Abs(Math.Sin(ay * 9.5))) * Smooth(0.08, 0.35, ax) * (1.0 - Smooth(0.65, 0.95, r));
            best = Math.Max(best, Math.Clamp((1.0 - Math.Min(spine, 1.0) * 0.68) * (1.0 - Math.Pow(r, 1.45)) * spur, 0.0, 1.0));
        }
        return best;
    }

    private static double Smooth(double from, double to, double value)
    {
        double s = Math.Clamp((value - from) / (to - from), 0.0, 1.0);
        return s * s * (3.0 - 2.0 * s);
    }

    // Star-shaped polar wedge lookup on the mountain polygon: below 0 outside, else edge distance in metres.
    private double MountainEdge(int index, Vector2 at)
    {
        Vector2 centre = _centres[index], radii = _radii[index];
        Vector2 r = at - centre;
        int first = index * Sides;
        if (r.LengthSquared() < 1e-8) return Math.Min((double)radii.X, radii.Y) * _unitExact;
        double phi = Math.Atan2((double)r.Y / radii.Y, (double)r.X / radii.X) % Math.Tau;
        if (phi < 0.0) phi += Math.Tau;
        int k0 = (int)(phi / Math.Tau * Sides) % Sides;
        bool inside = false;
        foreach (int dk in stackalloc[] { 0, -1, 1, -2, 2 })
        {
            int k = (k0 + dk + Sides) % Sides;
            Vector2 a = _polys[first + k] - centre;
            Vector2 b = _polys[first + (k + 1) % Sides] - centre;
            if (a.Cross(r) >= -1e-5 && r.Cross(b) >= -1e-5)
            {
                if ((b - a).Cross(r - a) < 0.0) return -1.0;
                inside = true;
                break;
            }
        }
        if (!inside && !Geometry2D.IsPointInPolygon(at, _polys.AsSpan(first, Sides).ToArray())) return -1.0;
        double best = double.PositiveInfinity;
        for (int dk = -3; dk < 4; dk++)
        {
            int k = (k0 + dk + Sides) % Sides;
            best = Math.Min(best, at.DistanceTo(Geometry2D.GetClosestPointToSegment(at, _polys[first + k], _polys[first + (k + 1) % Sides])));
        }
        return best * _unitExact;
    }
}
