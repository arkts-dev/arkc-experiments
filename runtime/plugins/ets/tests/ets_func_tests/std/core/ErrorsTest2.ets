/*
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

const success = 0
const fail = 1

function main(): int {
    const suite = new arktest.ArkTestsuite('Errors API tests')

    suite.addTest('Create an Error object with a message', testCreateError)
    suite.addTest('Throw an Error and catch it', testThrowError)
    suite.addTest('Validate the message of the caught Error', testErrorMessage)
    suite.addTest('Error object with cause', testErrorWithCause)
    suite.addTest('Create an AggregateError object with an array of errors', testCreateAggregateError)
    suite.addTest('Create an AggregateError object with an Array<Error>', testCreateAggregateErrorFromArray)
    suite.addTest('Validate the message of the AggregateError', testAggregateErrorMessage)
    suite.addTest('EvalError with message and options', testEvalError)
    suite.addTest('RangeError with message and options', testRangeError)
    suite.addTest('ReferenceError with message and options', testReferenceError)
    suite.addTest('SyntaxError with message and options', testSyntaxError)
    suite.addTest('TypeError with message and options', testTypeError)
    suite.addTest('URIError with message and options', testURIError)

    return suite.run()
}

function checkMessageAndName(
    err: Throwable,
    errSc: Throwable,
    expectedMessage: string,
    expectedName: string
): boolean {
    const result =
        errSc.message == err.message &&
        err.message == expectedMessage &&
        errSc.name == err.name &&
        err.name == expectedName
    return result
}

function testErrorHelper(
    factoryUsingConstructor: (x?: string) => Throwable,
    factoryUsingStaticInvoke: (x?: string) => Throwable,
    name: string,
    message: string
) {
    const errorEmptyMessage = factoryUsingConstructor()
    const errorStaticEmptyMessage = factoryUsingStaticInvoke()
    arktest.assertTrue(
        checkMessageAndName(errorEmptyMessage, errorStaticEmptyMessage, '', name),
        `Error in check "${name}" error class with empty message`
    )
    const errorWithMessage = factoryUsingConstructor(message)
    const errorStaticWithMessage = factoryUsingStaticInvoke(message)
    arktest.assertTrue(
        checkMessageAndName(
            errorWithMessage,
            errorStaticWithMessage,
            message,
            name
        ),
        `Error in check "${name}" error class with message: "${message}"`
    )
}

function testCreateError() {
    testErrorHelper(
        (x?: string) => new Error(x),
        (x?: string) => Error(x),
        'Error',
        'Test Error'
    )
    const cause = new Exception('Cause')
    arktest.assertEQ(Error('Test Error', {cause: cause}).cause, cause)
}

function testThrowError() {
    try {
        throw new Error('Test throw')
    } catch (err) {
        return
    }
}

function testErrorMessage() {
    try {
        throw new Error('Error message test')
    } catch (err) {
        arktest.assertEQ(err.message, 'Error message test')
        return
    }
}

function testErrorWithCause() {
    const options: ErrorOptions = {cause: new Exception('Test cause')}
    const err = new Error('Test error with cause', options)
    const errSc = Error('Test error with cause', options)
    arktest.assertEQ(errSc.cause, err.cause)
    arktest.assertEQ(err.cause, options.cause)
}

function testCreateAggregateError() {
    const errors = [new Error('Error 1'), new Error('Error 2')]
    let aggErr = new AggregateError(errors, 'Aggregate error message')
    arktest.assertEQ(aggErr.errors.length, 2)
    arktest.assertEQ(aggErr.message, 'Aggregate error message')

    // Note(ivan-tyulyandin): the code below has to moved into generated tests
    // after internal issue #20142 is resolved
    const errInArr = [new Error()]
    const emptyStr = ''
    const nonEmptyStr = 'text'
    const errOpts = {} as ErrorOptions
    const assertMsg = 'length of errors has to be 1'

    // create AggregateError with args: Error
    aggErr = new AggregateError(errInArr)
    arktest.assertEQ(aggErr.errors.length,  1, assertMsg)
    arktest.assertEQ(errInArr[0], aggErr.errors[0])

    // create AggregateError with args: Error, undefined
    aggErr = new AggregateError(errInArr, undefined)
    arktest.assertEQ(aggErr.errors.length,  1, assertMsg)
    arktest.assertEQ(errInArr[0], aggErr.errors[0])
    arktest.assertEQ<string, object | undefined>(emptyStr, aggErr.message)

    // create AggregateError with args: Error, undefined, undefined
    aggErr = new AggregateError(errInArr, undefined)
    arktest.assertEQ(aggErr.errors.length,  1, assertMsg)
    arktest.assertEQ(errInArr[0], aggErr.errors[0])
    arktest.assertEQ<string, object | undefined>(emptyStr, aggErr.message)
    arktest.assertEQ(undefined, aggErr.cause)

    // create AggregateError with args: Error, ''
    aggErr = new AggregateError(errInArr, emptyStr)
    arktest.assertEQ(aggErr.errors.length,  1, assertMsg)
    arktest.assertEQ(errInArr[0], aggErr.errors[0])
    arktest.assertEQ<string, string>(emptyStr, aggErr.message)

    // create AggregateError with args: Error, 'text'
    aggErr = new AggregateError(errInArr, nonEmptyStr)
    arktest.assertEQ(aggErr.errors.length,  1, assertMsg)
    arktest.assertEQ(errInArr[0], aggErr.errors[0])
    arktest.assertEQ<string, string>(nonEmptyStr, aggErr.message)

    // create AggregateError with args: Error, '', undefined
    aggErr = new AggregateError(errInArr, emptyStr)
    arktest.assertEQ(aggErr.errors.length,  1, assertMsg)
    arktest.assertEQ(errInArr[0], aggErr.errors[0])
    arktest.assertEQ<string, string>(emptyStr, aggErr.message)
    arktest.assertEQ(undefined, aggErr.cause)

    // create AggregateError with args: Error, 'text', undefined
    aggErr = new AggregateError(errInArr, nonEmptyStr, undefined)
    arktest.assertEQ(aggErr.errors.length,  1, assertMsg)
    arktest.assertEQ(errInArr[0], aggErr.errors[0])
    arktest.assertEQ<string, string>(nonEmptyStr, aggErr.message)
    arktest.assertEQ(undefined, aggErr.cause)

    // create AggregateError with args: Error, undefined, ErrorOptions
    aggErr = new AggregateError(errInArr, undefined, errOpts)
    arktest.assertEQ(aggErr.errors.length,  1, assertMsg)
    arktest.assertEQ(errInArr[0], aggErr.errors[0])
    arktest.assertEQ<string, object | undefined>(emptyStr, aggErr.message)
    arktest.assertEQ(errOpts.cause, aggErr.cause)

    // create AggregateError with args: Error, '', ErrorOptions
    aggErr = new AggregateError(errInArr, emptyStr, errOpts)
    arktest.assertEQ(aggErr.errors.length,  1, assertMsg)
    arktest.assertEQ(errInArr[0], aggErr.errors[0])
    arktest.assertEQ<string, string>(emptyStr, aggErr.message)
    arktest.assertEQ(errOpts.cause, aggErr.cause)

    // create AggregateError with args: Error, 'text', ErrorOptions
    aggErr = new AggregateError(errInArr, nonEmptyStr, errOpts)
    arktest.assertEQ(aggErr.errors.length,  1, assertMsg)
    arktest.assertEQ(errInArr[0], aggErr.errors[0])
    arktest.assertEQ<string, string>(nonEmptyStr, aggErr.message)
    arktest.assertEQ(errOpts.cause, aggErr.cause)
}

function testCreateAggregateErrorFromArray() {
    const errors = Array.from<Error>([
        new Error('Error 1'),
        new Error('Error 2')
    ])
    const aggErr = new AggregateError(errors, 'Aggregate error message')
    arktest.assertEQ(aggErr.errors.length, 2)
    arktest.assertEQ(aggErr.message, 'Aggregate error message')
}

function testAggregateErrorMessage() {
    const aggErr = new AggregateError(
        [] as Error[],
        'Test aggregate error message'
    )
    arktest.assertEQ(aggErr.message, 'Test aggregate error message')
}

function testEvalError() {
    testErrorHelper(
        (x?: string) => new EvalError(x),
        (x?: string) => EvalError(x),
        'EvalError',
        'Test EvalError'
    )
    const cause = new Exception('Test cause')
    arktest.assertEQ(EvalError('Test EvalError', {cause: cause}).cause, cause)
}

function testRangeError() {
    testErrorHelper(
        (x?: string) => new RangeError(x),
        (x?: string) => RangeError(x),
        'RangeError',
        'Test RangeError'
    )
    const cause = new Exception('Test cause')
    arktest.assertEQ(RangeError('Test RangeError', {cause: cause}).cause, cause)
}

function testReferenceError() {
    testErrorHelper(
        (x?: string) => new ReferenceError(x),
        (x?: string) => ReferenceError(x),
        'ReferenceError',
        'Test ReferenceError'
    )
    const cause = new Exception('Test cause')
    arktest.assertEQ(ReferenceError('Test ReferenceError', {cause: cause}).cause, cause)
}

function testSyntaxError() {
    testErrorHelper(
        (x?: string) => new SyntaxError(x),
        (x?: string) => SyntaxError(x),
        'SyntaxError',
        'Test SyntaxError'
    )
    const cause = new Exception('Test cause')
    arktest.assertEQ(SyntaxError('Test SyntaxError', {cause: cause}).cause, cause)
}

function testTypeError() {
    testErrorHelper(
        (x?: string) => new TypeError(x),
        (x?: string) => TypeError(x),
        'TypeError',
        'Test TypeError'
    )
    const cause = new Exception('Test cause')
    arktest.assertEQ(TypeError('Test TypeError', {cause: cause}).cause, cause)
}

function testURIError() {
    testErrorHelper(
        (x?: string) => new URIError(x),
        (x?: string) => URIError(x),
        'URIError',
        'Test URIError'
    )
    const cause = new Exception('Test cause')
    arktest.assertEQ(URIError('Test URIError', {cause: cause}).cause, cause)
}
