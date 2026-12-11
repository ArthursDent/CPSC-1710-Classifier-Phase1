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
