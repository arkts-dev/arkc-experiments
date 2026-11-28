# ProxyComplexTests

This versioned project retains every original class/interface declaration,
method body, caller function, assertion and test registration from the former
functional test. Module imports and exports supply the compilation boundaries.

`contracts` and `implementation` are the only loaded library modules. The
implementation is checked against a view before `A1.foo(char)`,
`E1.foo(double)`, `E4.foo(char)`, and `K1<T>.foo(T)` were introduced. The caller
uses the complete contracts and the unchanged implementation declarations.
Neither checking view contributes runtime bytecode.

This preserves the original VM default-method cases: recompiling the classes
against the complete interfaces would insert adapters for the new primitive
entries and would reject EImpl's ambiguous implementation of foo(char).
The runtime still receives the original hierarchy and method contracts.

The existing project-test harness runs this test at frontend optimization level
2 in interpreter, JIT and AOT modes supported by the build. Frontend brief/CI
profiles include its C++ and IRTOC interpreter targets.
