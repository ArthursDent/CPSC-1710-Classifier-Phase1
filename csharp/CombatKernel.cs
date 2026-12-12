using System;
using Godot;

// Which observers are close enough to possibly see a point: the first range test of
// forces_core.gd _can_see, run over every observer.
public partial class CombatKernel : RefCounted
{
    // Indices in observer order. "Not greater than" keeps NaN inputs, as _can_see does.
    public int[] Within(Vector2 at, Vector2[] positions, double[] maxima)
    {
        Span<int> hits = positions.Length <= 1024 ? stackalloc int[positions.Length] : new int[positions.Length];
        int count = 0;
        for (int i = 0; i < positions.Length; i++)
            if (!(at.DistanceSquaredTo(positions[i]) > maxima[i] * maxima[i]))
                hits[count++] = i;
        return hits[..count].ToArray();
    }

    // Within with one range for every position (an aircraft's target shortlist).
    public int[] WithinRange(Vector2 at, Vector2[] positions, double reach)
    {
        Span<int> hits = positions.Length <= 1024 ? stackalloc int[positions.Length] : new int[positions.Length];
        int count = 0;
        for (int i = 0; i < positions.Length; i++)
            if (!(at.DistanceSquaredTo(positions[i]) > reach * reach))
                hits[count++] = i;
        return hits[..count].ToArray();
    }

    // forces_core.gd _building_blocks over one pass's footprints: set at _begin_pass_footprints, as
    // position, size pairs. Shared by every Forces, which is safe because passes are synchronous.
    private Rect2[] _footprints = Array.Empty<Rect2>();

    public void SetFootprints(Vector2[] pairs)
    {
        _footprints = new Rect2[pairs.Length / 2];
        for (int i = 0; i < _footprints.Length; i++) _footprints[i] = new Rect2(pairs[2 * i], pairs[2 * i + 1]);
    }

    // Skips up to three footprint indices (-1: none): the subject, the observer and a train's yard.
    public bool Blocked(Vector2 from, Vector2 to, int skipA, int skipB, int skipC)
    {
        Rect2 span = new Rect2(from, Vector2.Zero).Expand(to).Grow(0.01f);
        for (int i = 0; i < _footprints.Length; i++)
        {
            if (i == skipA || i == skipB || i == skipC) continue;
            Rect2 rect = _footprints[i];
            if (!rect.Intersects(span, true) || rect.HasPoint(from) || rect.HasPoint(to)) continue;
            Vector2 a = rect.Position, b = new Vector2(rect.End.X, rect.Position.Y), c = rect.End, d = new Vector2(rect.Position.X, rect.End.Y);
            // The engine's own segment test, so answers match _rect_blocks bit for bit.
            if (Crosses(from, to, a, b) || Crosses(from, to, b, c) || Crosses(from, to, c, d) || Crosses(from, to, d, a)) return true;
        }
        return false;
    }

    private static bool Crosses(Vector2 from, Vector2 to, Vector2 a, Vector2 b) =>
        Geometry2D.SegmentIntersectsSegment(from, to, a, b).VariantType != Variant.Type.Nil;

    // Within for many points in one call: per point, a count then that many indices. A non-finite point
    // gets count -1 ("every observer"), as forces_core.gd _observation_candidates returns the whole list.
    public int[] WithinEach(Vector2[] points, Vector2[] positions, double[] maxima)
    {
        var flat = new System.Collections.Generic.List<int>(points.Length * 4);
        foreach (Vector2 at in points)
        {
            if (!at.IsFinite()) { flat.Add(-1); continue; }
            int head = flat.Count;
            flat.Add(0);
            for (int i = 0; i < positions.Length; i++)
                if (!(at.DistanceSquaredTo(positions[i]) > maxima[i] * maxima[i]))
                    flat.Add(i);
            flat[head] = flat.Count - head - 1;
        }
        return flat.ToArray();
    }
}
