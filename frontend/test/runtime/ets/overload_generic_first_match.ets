/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

class A {}
class B extends A {}

class Reader<T extends A> {
    read(value: T): string { return "first"; }
    read(value: B): string { return "second"; }
}

class ReversedReader<T extends A> {
    read(value: B): string { return "second"; }
    read(value: T): string { return "first"; }
}

class InheritedReader extends Reader<B> {}
class InheritedReversedReader extends ReversedReader<B> {}

function invokeEither(reader: Reader<B> | ReversedReader<B>, key: B): string {
    return reader.read(key);
}

interface Entry<T extends A> {
    read(value: T): string { return "first"; }
    read(value: B): string { return "second"; }
}

class EntryImplementation<T extends A> implements Entry<T> {}

function invokeEntry(reader: Entry<B>, key: B): string { return reader.read(key); }

class PrivateReader<T extends A> {
    private read(value: T): string { return "private"; }
    public read(value: B): string { return "public"; }
}

class PublicReader extends PrivateReader<B> {}

function main(): void {
    const key = new B();
    const reader = new Reader<B>();
    const reversed = new ReversedReader<B>();
    arktest.assertEQ(reader.read(key), "first");
    arktest.assertEQ(reversed.read(key), "second");
    arktest.assertEQ(invokeEither(reader, key), "first");
    arktest.assertEQ(invokeEither(reversed, key), "second");
    const inherited = new InheritedReader();
    const inheritedReversed = new InheritedReversedReader();
    arktest.assertEQ(inherited.read(key), "first");
    arktest.assertEQ(inheritedReversed.read(key), "second");
    arktest.assertEQ(invokeEither(inherited, key), "first");
    arktest.assertEQ(invokeEither(inheritedReversed, key), "second");
    arktest.assertEQ(invokeEntry(new EntryImplementation<B>(), key), "first");
    arktest.assertEQ(new PublicReader().read(key), "public");
}
