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

import { Assert } from "@koalaui/harness"
import { CreateSurfaceCommand, DeleteSurfaceCommand, UpdateSurfaceCommand, Command } from "arktsx.a2ui"
import { CreateComponentCommand, AttachComponentCommand, UpdateDynamicStringValueCommand, UpdateDynamicNumberValueCommand, UpdateDynamicBooleanValueCommand, UpdateDynamicStringListValueCommand, DeleteDynamicValueCommand, ComponentCommonOptions } from "arktsx.a2ui"

/**
 * Test serialization of SurfaceCommand classes
 */
export async function main(): Promise<void> {
    console.log("[A2UISerialization] Testing SurfaceCommand serialization");

    // Test CreateSurfaceCommand
    {
        const cmd = new CreateSurfaceCommand("surface-1", "chat-catalog", true)
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const version = json.tryGetElement("version")?.tryAsString()
        Assert.equal(version, "v0.9")

        const createSurface = json.tryGetElement("createSurface")
        Assert.isDefined(createSurface)
        Assert.equal(createSurface!.jsonType, jsonx.JsonType.JsonObject)

        const surfaceId = createSurface!.tryGetElement("surfaceId")?.tryAsString()
        Assert.equal(surfaceId, "surface-1")

        const catalogId = createSurface!.tryGetElement("catalogId")?.tryAsString()
        Assert.equal(catalogId, "chat-catalog")

        const sendDataModel = createSurface!.tryGetElement("sendDataModel")?.tryAsBoolean()
        Assert.equal(sendDataModel, true)
    }

    // Test DeleteSurfaceCommand
    {
        const cmd = new DeleteSurfaceCommand("surface-2")
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const version = json.tryGetElement("version")?.tryAsString()
        Assert.equal(version, "v0.9")

        const deleteSurface = json.tryGetElement("deleteSurface")
        Assert.isDefined(deleteSurface)
        Assert.equal(deleteSurface!.jsonType, jsonx.JsonType.JsonObject)

        const surfaceId = deleteSurface!.tryGetElement("surfaceId")?.tryAsString()
        Assert.equal(surfaceId, "surface-2")
    }

    // Test UpdateSurfaceCommand with dynamic commands
    {
        const dynamicCommands: Command[] = [
            new UpdateDynamicStringValueCommand("/name", "John"),
            new UpdateDynamicNumberValueCommand("/age", 30),
            new UpdateDynamicBooleanValueCommand("/active", true),
            new UpdateDynamicStringListValueCommand("/tags", ["user", "premium"])
        ]

        const cmd = new UpdateSurfaceCommand("surface-3", dynamicCommands)
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const surfaceId = json.tryGetElement("surfaceId")?.tryAsString()
        Assert.equal(surfaceId, "surface-3")

        const commandType = json.tryGetElement("commandType")?.tryAsString()
        Assert.equal(commandType, "dynamic")

        const subcommands = json.tryGetElement("subcommands")
        Assert.isDefined(subcommands)
        Assert.equal(subcommands!.jsonType, jsonx.JsonType.JsonArray)

        const subcommandArray = subcommands!.asArray()
        Assert.equal(subcommandArray.length, 4)
    }

    // Test UpdateSurfaceCommand with component commands
    {
        const props = new ComponentCommonOptions("comp-1")
        const componentCommands: Command[] = [
            new CreateComponentCommand("Text", props),
            new AttachComponentCommand("comp-1", "root")
        ]

        const cmd = new UpdateSurfaceCommand("surface-4", componentCommands)
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const surfaceId = json.tryGetElement("surfaceId")?.tryAsString()
        Assert.equal(surfaceId, "surface-4")

        const commandType = json.tryGetElement("commandType")?.tryAsString()
        Assert.equal(commandType, "component")

        const subcommands = json.tryGetElement("subcommands")
        Assert.isDefined(subcommands)
        Assert.equal(subcommands!.jsonType, jsonx.JsonType.JsonArray)

        const subcommandArray = subcommands!.asArray()
        Assert.equal(subcommandArray.length, 2)
    }

    console.log("[A2UISerialization] SurfaceCommand serialization tests passed")
}

/**
 * Test serialization of Command classes
 */
export async function testCommandSerialization(): Promise<void> {
    console.log("[A2UISerialization] Testing Command serialization")

    // Test CreateComponentCommand
    const t1 = () => {
        const props = new ComponentCommonOptions("button-1")
        const cmd = new CreateComponentCommand("Button", props)
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const component = json.tryGetElement("component")?.tryAsString()
        Assert.equal(component, "Button")

        const id = json.tryGetElement("id")?.tryAsString()
        Assert.equal(id, "button-1")
    }
    t1()

    // Test AttachComponentCommand
    const t2 = () => {
        const cmd = new AttachComponentCommand("child-1", "parent-1", "after-1")
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const id = json.tryGetElement("id")?.tryAsString()
        Assert.equal(id, "child-1")

        const parentId = json.tryGetElement("parentId")?.tryAsString()
        Assert.equal(parentId, "parent-1")

        const afterId = json.tryGetElement("afterId")?.tryAsString()
        Assert.equal(afterId, "after-1")
    }
    t2()

    // Test UpdateDynamicStringValueCommand
    const t3 = () => {
        const cmd = new UpdateDynamicStringValueCommand("/message", "Hello World")
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const path = json.tryGetElement("path")?.tryAsString()
        Assert.equal(path, "/message")

        const value = json.tryGetElement("value")?.tryAsString()
        Assert.equal(value, "Hello World")
    }
    t3()

    // Test UpdateDynamicNumberValueCommand
    const t4 = () => {
        const cmd = new UpdateDynamicNumberValueCommand("/count", 42)
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const path = json.tryGetElement("path")?.tryAsString()
        Assert.equal(path, "/count")

        const value = json.tryGetElement("value")?.tryAsDouble()
        Assert.equal(value, 42)
    }
    t4()

    // Test UpdateDynamicBooleanValueCommand
    const t5 = () => {
        const cmd = new UpdateDynamicBooleanValueCommand("/enabled", false)
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const path = json.tryGetElement("path")?.tryAsString()
        Assert.equal(path, "/enabled")

        const value = json.tryGetElement("value")?.tryAsBoolean()
        Assert.equal(value, false)
    }
    t5()

    // Test UpdateDynamicStringListValueCommand
    const t6 = () => {
        const cmd = new UpdateDynamicStringListValueCommand("/items", ["apple", "banana", "cherry"])
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const path = json.tryGetElement("path")?.tryAsString()
        Assert.equal(path, "/items")

        const value = json.tryGetElement("value")
        Assert.isDefined(value)
        Assert.equal(value!.jsonType, jsonx.JsonType.JsonArray)

        const array = value!.asArray()
        Assert.equal(array.length, 3)

        const first = array[0].tryAsString()
        Assert.equal(first, "apple")

        const second = array[1].tryAsString()
        Assert.equal(second, "banana")

        const third = array[2].tryAsString()
        Assert.equal(third, "cherry")
    }
    t6()

    // Test DeleteDynamicValueCommand
    const t7 = () => {
        const cmd = new DeleteDynamicValueCommand("/temp")
        const json = cmd.toJson()
        Assert.isDefined(json)
        Assert.equal(json.jsonType, jsonx.JsonType.JsonObject)

        const path = json.tryGetElement("path")?.tryAsString()
        Assert.equal(path, "/temp")
    }
    t7()

    console.log("[A2UISerialization] Command serialization tests passed")
}

/**
 * Main test function that runs all serialization tests
 */
export async function testA2UISerialization(): Promise<void> {
    console.log("[A2UISerialization] Starting A2UI serialization tests")
    await main()
    await testCommandSerialization()
    console.log("[A2UISerialization] All serialization tests passed")
}
