..
    Copyright (c) 2024 Huawei Device Co., Ltd.
    Licensed under the Apache License, Version 2.0 (the "License");
    you may not use this file except in compliance with the License.
    You may obtain a copy of the License at
    http://www.apache.org/licenses/LICENSE-2.0
    Unless required by applicable law or agreed to in writing, software
    distributed under the License is distributed on an "AS IS" BASIS,
    WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
    See the License for the specific language governing permissions and
    limitations under the License.

Optional checks
===============

Final classes and methods
-------------------------

With ``ets-suggest-final``, the compiler suggests marking a class
``final`` when it sees no subclass in the module. It skips exported
classes. It also checks which methods are overridden, including through
generic base classes. The suppression names are ``suggest-final-class``
and ``suggest-final-method``.

.. code-block:: typescript

    class A { f(): void {} }
    final class B extends A { override f(): void {} }
    class C { f(): void {} }

Only ``C`` and ``C.f`` receive suggestions. Marking either one final
restricts later inheritance.

Unused type parameters
----------------------

With ``ets-annotation-unused-generic-alias-warn``, the compiler reports
unused type parameters of a type alias. In ``type Alias<T> = string``,
the alias never refers to ``T``. The suppression name is
``unused-alias-parameter``.
