# ProxyComplexTests

The VM loads the interfaces from `contracts` and the target classes from
`implementation`. The two checking views supply declarations only.

The targets compile against `contract-view`, before the addition of
`A1.foo(char)`, `B2.foo(Derived)`, `D1.foo(Derived)`, `E1.foo(double)`,
`E4.foo(char)`, `E6.foo(Base)`, `F1.foo(Derived)`, `K1<T>.foo(T)` and
`R1.foo(Int)`. The caller sees the full interfaces and the target declarations
in `implementation-view`.

The proxy must keep different prototypes separate. In particular,
`B1.foo(Base)` reaches the first target, while `B2.foo(Derived)` reaches
the second target and fails because it lacks that method. For the shared
`E2.foo(Base)` entry, a default in E3 and an abstract redeclaration in E6
conflict. The unrelated `EImpl.foo(Object)` cannot resolve that conflict.
