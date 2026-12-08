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
}
