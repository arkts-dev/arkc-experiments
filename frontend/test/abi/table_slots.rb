# Copyright (c) 2024-2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

require_relative '../../public/abi'

def expect_failure(message)
  begin
    yield
  rescue RuntimeError => error
    raise error unless error.message.include?(message)
    return
  end
  raise "Expected ABI guard: #{message}"
end

first = 'void (*First)(es2panda_Context *context);'
second = 'int (*Second)(es2panda_Context *context, int value);'
signature = Es2pandaLibApi.method(:abi_signature)
baseline = [['First', signature.call(first)], ['Second', signature.call(second)]]
live = { 'First' => first, 'Second' => second }

slots = Es2pandaLibApi.abi_slots(live, baseline)
raise 'Supported API order changed' unless slots.map { |slot| slot[:function] } == %w[First Second]

retired = [['First', signature.call(first), 'retired'], baseline[1]]
slots = Es2pandaLibApi.abi_slots({ 'Second' => second }, retired)
raise 'Retired slot moved the supported API' unless slots[1][:function] == 'Second'
raise 'Retired slot still calls code' unless slots[0][:function] == 'nullptr'
raise 'Retired declaration was not reserved' unless slots[0][:declaration] == 'void (*ReservedGeneratedSlot0)(void);'

expect_failure('Active C API entry disappeared') { Es2pandaLibApi.abi_slots({ 'Second' => second }, baseline) }
expect_failure('C API signature changed') do
  Es2pandaLibApi.abi_slots(live.merge('Second' => second.sub('int value', 'float value')), baseline)
end
expect_failure('New C API entries require an explicit ABI registry update') do
  Es2pandaLibApi.abi_slots(live.merge('Extra' => 'void (*Extra)(void);'), baseline)
end
expect_failure('Retired C API entry is still generated') { Es2pandaLibApi.abi_slots(live, retired) }
puts 'Generated API order, retirement, signature and presence guards passed.'

# Removing the first C++ overload must not rename or move the retained overload's API.
aliased = [retired[0], ['Second', signature.call(second), nil, 'First']]
raw_second = second.sub('(*Second)', '(*First)')
slots = Es2pandaLibApi.abi_slots({ 'First' => raw_second }, aliased)
raise 'Retired overload still calls code' unless slots[0][:function] == 'nullptr'
raise 'Retained overload export changed' unless slots[1][:function] == 'Second'
raise 'Retained overload declaration changed' unless slots[1][:declaration] == second
raise 'Retained C symbol changed' unless Es2pandaLibApi.abi_export_name('First', aliased) == 'Second'
expect_failure('C API signature changed') do
  Es2pandaLibApi.abi_slots({ 'First' => raw_second.sub('int value', 'float value') }, aliased)
end
expect_failure('C API export alias source disappeared') do
  Es2pandaLibApi.abi_slots({ 'Second' => second }, aliased)
end
expect_failure('Duplicate C API slot after export alias') do
  Es2pandaLibApi.abi_slots({ 'First' => raw_second, 'Second' => second }, aliased)
end
expect_failure('Retired C API entry has an export alias') do
  Es2pandaLibApi.abi_slots({}, [['First', signature.call(first), 'retired', 'RawFirst']])
end
expect_failure('Duplicate C API export alias source') do
  Es2pandaLibApi.abi_slots({}, [['First', signature.call(first), nil, 'Raw'],
                             ['Second', signature.call(second), nil, 'Raw']])
end
puts 'Retained overload slot, export and signature guards passed.'
