/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import { assert, suite, test } from '@koalaui/harness'
import { initCurrentStateManager } from 'arkui.incremental.runtime'
import { DatabaseStorage, JsonConverter, JsonSerializer, NamedStateMap } from 'arktsx.persist'

export const DATABASE_TEST: string = 'database.test.ets'

interface NamedNumber {
    name: string
    value: number
}

const NamedNumberSerializer = JsonSerializer.create<NamedNumber>((json) => ({
    name: JsonConverter.toString(json.getElement('name')),
    value: JsonConverter.toNumber(json.getElement('value')),
}))

function path(name: string) {
    return `/tmp/arktsx/persist/test/${name}-${Date.now()}.db`
}

export function main(): void {
    suite('DatabaseStorage') {

        test('create database and modify states') {
            initCurrentStateManager(true)
            const db = new NamedStateMap(new DatabaseStorage(path('states')))

            const myString = db.getState<string>('myString', 'initial')
            const myBoolean = db.getState('myBoolean', true)
            const myInteger = db.getState('myInteger', 123)
            const myNumber = db.getState('myNumber', 3.14)

            assert.equal(myString.value, 'initial')
            assert.equal(myBoolean.value, true)
            assert.equal(myInteger.value, 123)
            assert.equal(myNumber.value, 3.14)

            myString.value = 'modified'
            myBoolean.value = !myBoolean.value
            myInteger.value = -myInteger.value
            myNumber.value = 0

            assert.equal(myString.value, 'modified')
            assert.equal(myBoolean.value, false)
            assert.equal(myInteger.value, -123)
            assert.equal(myNumber.value, 0)

            db.dispose()
        }

        suite('serialize strings and primitives') {

            test('restore non-modified states') {
                initCurrentStateManager(true)
                const sharedPath = path('shared')

                const dbCreated = new NamedStateMap(new DatabaseStorage(sharedPath))

                const stringCreated = dbCreated.getState<string>('myString', 'initial')
                const booleanCreated = dbCreated.getState('myBoolean', true)
                const integerCreated = dbCreated.getState('myInteger', 123)
                const numberCreated = dbCreated.getState('myNumber', 3.14)

                assert.equal(stringCreated.value, 'initial')
                assert.equal(booleanCreated.value, true)
                assert.equal(integerCreated.value, 123)
                assert.equal(numberCreated.value, 3.14)

                dbCreated.dispose()

                const dbOpened = new NamedStateMap(new DatabaseStorage(sharedPath))

                const stringOpened = dbOpened.getState<string>('myString', '')
                const booleanOpened = dbOpened.getState('myBoolean', false)
                const integerOpened = dbOpened.getState('myInteger', 0)
                const numberOpened = dbOpened.getState('myNumber', 0.0)

                assert.equal(stringOpened.value, 'initial')
                assert.equal(booleanOpened.value, true)
                assert.equal(integerOpened.value, 123)
                assert.equal(numberOpened.value, 3.14)

                assert.notEqual(stringCreated, stringOpened)
                assert.notEqual(booleanCreated, booleanOpened)
                assert.notEqual(integerCreated, integerOpened)
                assert.notEqual(numberCreated, numberOpened)

                dbOpened.dispose()
            }

            test('restore modified states') {
                initCurrentStateManager(true)
                const sharedPath = path('shared-modify')

                const dbCreated = new NamedStateMap(new DatabaseStorage(sharedPath))

                const stringCreated = dbCreated.getState<string>('myString', 'initial')
                const booleanCreated = dbCreated.getState('myBoolean', true)
                const integerCreated = dbCreated.getState('myInteger', 123)
                const numberCreated = dbCreated.getState('myNumber', 3.14)

                stringCreated.value = 'modified'
                booleanCreated.value = !booleanCreated.value
                integerCreated.value = -integerCreated.value
                numberCreated.value = 0

                assert.equal(stringCreated.value, 'modified')
                assert.equal(booleanCreated.value, false)
                assert.equal(integerCreated.value, -123)
                assert.equal(numberCreated.value, 0)

                dbCreated.dispose()

                const dbOpened = new NamedStateMap(new DatabaseStorage(sharedPath))

                const stringOpened = dbOpened.getState<string>('myString', '')
                const booleanOpened = dbOpened.getState('myBoolean', true)
                const integerOpened = dbOpened.getState('myInteger', 0)
                const numberOpened = dbOpened.getState('myNumber', 0.0)

                assert.equal(stringOpened.value, 'modified')
                assert.equal(booleanOpened.value, false)
                assert.equal(integerOpened.value, -123)
                assert.equal(numberOpened.value, 0)

                assert.notEqual(stringCreated, stringOpened)
                assert.notEqual(booleanCreated, booleanOpened)
                assert.notEqual(integerCreated, integerOpened)
                assert.notEqual(numberCreated, numberOpened)

                dbOpened.dispose()
            }

            test('delete disposed states') {
                initCurrentStateManager(true)
                const sharedPath = path('shared-delete')

                const dbCreated = new NamedStateMap(new DatabaseStorage(sharedPath))

                const stringCreated = dbCreated.getState<string>('myString', 'plus')
                const numberCreated = dbCreated.getState('myNumber', 3.14)

                assert.equal(stringCreated.value, 'plus')
                assert.equal(numberCreated.value, 3.14)
                assert.isFalse(stringCreated.disposed)
                assert.isFalse(numberCreated.disposed)
                stringCreated.dispose()
                numberCreated.dispose()
                assert.isTrue(stringCreated.disposed)
                assert.isTrue(numberCreated.disposed)

                dbCreated.dispose()

                const dbOpened = new NamedStateMap(new DatabaseStorage(sharedPath))

                const stringOpened = dbOpened.getState<string>('myString', 'minus')
                const numberOpened = dbOpened.getState('myNumber', -3.14)

                assert.equal(stringOpened.value, 'minus')
                assert.equal(numberOpened.value, -3.14)
                assert.isFalse(stringOpened.disposed)
                assert.isFalse(numberOpened.disposed)
                stringOpened.dispose()
                numberOpened.dispose()
                assert.isTrue(stringOpened.disposed)
                assert.isTrue(numberOpened.disposed)

                assert.notEqual(stringCreated, stringOpened)
                assert.notEqual(numberCreated, numberOpened)

                dbOpened.dispose()
            }
        }

        suite('serialize custom objects') {

            test('restore non-modified states') {
                initCurrentStateManager(true)
                const sharedPath = path('custom')

                const dbCreated = new NamedStateMap(new DatabaseStorage(sharedPath))

                const customCreated = dbCreated.getState<NamedNumber>('custom', () => ({ name: 'initial', value: 3.14 }), NamedNumberSerializer)

                assert.equal(customCreated.value.name, 'initial')
                assert.equal(customCreated.value.value, 3.14)

                dbCreated.dispose()

                const dbOpened = new NamedStateMap(new DatabaseStorage(sharedPath))

                const customOpened = dbOpened.getState<NamedNumber>('custom', () => { throw new Error('UNEXPECTED') }, NamedNumberSerializer)

                assert.equal(customOpened.value.name, 'initial')
                assert.equal(customOpened.value.value, 3.14)

                assert.notEqual(customCreated, customOpened)
                assert.notEqual(customCreated.value, customOpened.value)

                dbOpened.dispose()
            }

            test('restore modified states') {
                initCurrentStateManager(true)
                const sharedPath = path('custom-modify')

                const dbCreated = new NamedStateMap(new DatabaseStorage(sharedPath))

                const customCreated = dbCreated.getState<NamedNumber>('custom', () => ({ name: 'initial', value: 3.14 }), NamedNumberSerializer)

                customCreated.value = { name: 'modified', value: NaN }

                assert.equal(customCreated.value.name, 'modified')
                if (!isNaN(customCreated.value.value)) assert.fail(`actual '${customCreated.value.value}' is not NaN unexpectedly`)

                dbCreated.dispose()

                const dbOpened = new NamedStateMap(new DatabaseStorage(sharedPath))

                const customOpened = dbOpened.getState<NamedNumber>('custom', () => { throw new Error('UNEXPECTED') }, NamedNumberSerializer)

                assert.equal(customOpened.value.name, 'modified')
                if (!isNaN(customOpened.value.value)) assert.fail(`actual '${customOpened.value.value}' is not NaN unexpectedly`)

                assert.notEqual(customCreated, customOpened)
                assert.notEqual(customCreated.value, customOpened.value)

                dbOpened.dispose()
            }

            test('delete disposed states') {
                initCurrentStateManager(true)
                const sharedPath = path('custom-delete')

                const dbCreated = new NamedStateMap(new DatabaseStorage(sharedPath))

                const customCreated = dbCreated.getState<NamedNumber>('custom', () => ({ name: 'plus', value: 3.14 }), NamedNumberSerializer)

                assert.equal(customCreated.value.name, 'plus')
                assert.equal(customCreated.value.value, 3.14)
                assert.isFalse(customCreated.disposed)
                customCreated.dispose()
                assert.isTrue(customCreated.disposed)

                dbCreated.dispose()

                const dbOpened = new NamedStateMap(new DatabaseStorage(sharedPath))

                const customOpened = dbOpened.getState<NamedNumber>('custom', () => ({ name: 'minus', value: -3.14 }), NamedNumberSerializer)

                assert.equal(customOpened.value.name, 'minus')
                assert.equal(customOpened.value.value, -3.14)
                assert.isFalse(customOpened.disposed)
                customOpened.dispose()
                assert.isTrue(customOpened.disposed)

                assert.notEqual(customCreated, customOpened)
                assert.notEqual(customCreated.value, customOpened.value)

                dbOpened.dispose()
            }
        }

        suite('get non-reactive values') {

            test('should return supplier when no stored value') {
                const db = new NamedStateMap(new DatabaseStorage(path('fallback')))
                const value = db.get<string>('missing', 'defaultValue')
                assert.equal(value, 'defaultValue')
                db.dispose()
            }

            test('should return supplier for deleted state') {
                const sharedPath = path('deleted')

                const dbCreated = new NamedStateMap(new DatabaseStorage(sharedPath))

                const state = dbCreated.getState<string>('myString', 'initial')
                assert.equal(state.value, 'initial')
                state.value = 'modified'
                state.dispose()
                dbCreated.dispose()

                const dbOpened = new NamedStateMap(new DatabaseStorage(sharedPath))
                const value = dbOpened.get<string>('myString', 'fallback')
                assert.equal(value, 'fallback')
                dbOpened.dispose()
            }

            test('should read stored value') {
                const sharedPath = path('stored')

                const dbCreated = new NamedStateMap(new DatabaseStorage(sharedPath))

                const state = dbCreated.getState<string>('myString', 'initial')
                assert.equal(state.value, 'initial')
                state.value = 'modified'
                dbCreated.dispose()

                const dbOpened = new NamedStateMap(new DatabaseStorage(sharedPath))
                const value = dbOpened.get<string>('myString', 'fallback')
                assert.equal(value, 'modified')
                dbOpened.dispose()
            }
        }
    }
}
