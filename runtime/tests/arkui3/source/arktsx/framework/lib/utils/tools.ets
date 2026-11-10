export function apply<T>(destination: T, value: T | undefined, sideEffect: () => void): T {
    if (value !== undefined && destination !== value) {
        sideEffect()
        return value
    } else {
        return destination
    }
}

export function apply<T>(destination: T, value: T | undefined): T {
    if (value !== undefined && destination !== value) {
        return value
    } else {
        return destination
    }
}

export function endsWith(value: string, target: string): boolean {
    if (value.length < target.length) return false
    const tailSize = target.length
    const begin = value.length - target.length
    for (let i = 0; i < target.length; i++) {
        if (value[i + begin] !== target[i]) return false
    }
    return true
}

export function charCodeAt(value: string, index: int): int {
    if (index < 0 || index >= value.length || value.length == 0) {
        throw new RangeError(`Invalid index: ${index}`);
    }
    return value.charAt(index).toInt()
}

export function split(value: string, separator: string): string[] {
    if (separator.length !== 1)
        throw new Error(`Invalid separator length: ${separator.length}`)

    let array: string[] = []
    let begin: int = 0
    for (let i = 0; i < value.length; i++) {
        if (value[i] === separator) {
            array.push(value.substring(begin, i))
            begin = i + 1
        }
    }
    array.push(value.substring(begin, value.length))
    return array
}

export function includesSubstring(value: string, target: string): boolean {
    if (value.length == 0 || target.length == 0 || value.length < target.length)
        return false
    for (let i = 0; i < value.length && value.length - i >= target.length; i++) {
        if (value[i] == target[0] && value.substring(i, i + target.length) == target)
            return true
    }
    return false
}