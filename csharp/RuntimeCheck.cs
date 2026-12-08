using Godot;

// Proves GDScript can call into the built C# assembly (tests/test_world_terrain.gd).
public partial class RuntimeCheck : RefCounted
{
    public int Add(int a, int b) => a + b;
}
