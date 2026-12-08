using System;
using Godot;

// Which observers are close enough to possibly see a point: the first range test of
// forces_core.gd _can_see, run over every observer. Positions are a copy taken at Load.
public partial class CombatKernel : RefCounted
{
    private Vector2[] _positions = Array.Empty<Vector2>();
    private double[] _maxima = Array.Empty<double>();
    private int[] _hits = Array.Empty<int>();

    public void Load(Vector2[] positions, double[] maxima)
    {
        _positions = positions;
        _maxima = maxima;
        _hits = new int[positions.Length];
    }

    // Indices in Load order. "Not greater than" keeps NaN inputs, as _can_see does.
    public int[] Within(Vector2 at)
    {
        int count = 0;
        for (int i = 0; i < _positions.Length; i++)
            if (!(at.DistanceSquaredTo(_positions[i]) > _maxima[i] * _maxima[i]))
                _hits[count++] = i;
        return _hits.AsSpan(0, count).ToArray();
    }
}
