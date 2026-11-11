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

# Preserve the generated function table used by the pinned production SDK.
# The registry records original order/signature hashes and explicit retirements.
# Existing slots must never be reordered or reused; new APIs require review.
require 'digest'
require 'json'

module Es2pandaLibApi
  def abi_arguments(arguments, ignore_const = false)
    arguments&.filter_map do |argument|
      text = argument.lib_args_to_str
      next if text.strip.empty? || (ignore_const && text.strip == 'const')

      ", #{text}"
    end&.join.to_s
  end

  def abi_live_declarations
    declarations = {}
    add = lambda do |name, return_type, arguments|
      raise "Duplicate C API slot: #{name}" if declarations.key?(name)

      declarations[name] = "#{return_type}(*#{name})(#{arguments});"
    end
    ast_nodes&.each do |name|
      add.call("Is#{name}", 'bool ', 'es2panda_AstNode *ast') unless %w[AstNode TypeNode].include?(name)
    end
    scopes&.each do |name|
      add.call("ScopeIs#{name}", 'bool ', 'es2panda_Scope *scope') unless name == 'Scope'
    end
    ast_types&.each do |name|
      add.call("TypeIs#{name}", 'bool ', 'es2panda_Type *type') unless name == 'Type'
    end
    ast_variables&.each do |entry|
      add.call("VariableIs#{entry[1]}", 'bool ', 'es2panda_Variable *variable') unless entry[1] == 'Variable'
    end
    add.call('AstNodeName', 'char const *', 'es2panda_AstNode *ast')
    context = 'es2panda_Context *context'
    classes&.each do |_, namespace_classes|
      namespace_classes&.each do |name, data|
        data.class_constructors&.each do |constructor|
          arguments = abi_arguments(constructor['args'])
          suffix = name + constructor['overload']
          return_type = data.constructor_type.lib_type_to_str
          add.call("Create#{suffix}", return_type, context + arguments)
          if data.updater_allowed
            add.call("Update#{suffix}", return_type, context + ', es2panda_AstNode *original' + arguments)
          end
        end
        data.class_methods&.each do |method|
          cast = data.call_cast['call_var_str']
          arguments = context + (cast ? ", #{cast}" : '') + abi_arguments(method['args'], true)
          arguments += method['return_arg_to_str'].to_s
          add.call(name + method['overload_name'], method['return_type'].lib_type_to_str, arguments)
        end
      end
    end
    structs&.each do |name, data|
      data.struct_getters&.each do |method|
        arguments = context + data.call_cast['call_var_str'].to_s + method['return_arg_to_str'].to_s
        add.call(name + method['name'], method['return_type'].lib_type_to_str, arguments)
      end
    end
    declarations
  end

  def abi_signature(declaration)
    # Conservative spelling checks require review even for a parameter rename.
    Digest::SHA256.hexdigest(declaration.gsub(%r{/\*.*?\*/}m, '').gsub(/\s+/, ''))
  end

  def abi_slots(live = abi_live_declarations, baseline = nil)
    baseline ||= JSON.parse(File.read(File.join(__dir__, 'abi_slots.json')))
    unknown = live.keys - baseline.map(&:first)
    raise "New C API entries require an explicit ABI registry update: #{unknown.join(', ')}" unless unknown.empty?

    baseline.each_with_index.map do |(name, signature, status), index|
      if live.key?(name)
        raise "Retired C API entry is still generated: #{name}" if status == 'retired'
        raise "C API signature changed: #{name}" unless abi_signature(live[name]) == signature

        { name: name, declaration: live[name], function: name }
      else
        raise "Active C API entry disappeared: #{name}" unless status == 'retired'

        { name: name, declaration: "void (*ReservedGeneratedSlot#{index})(void);", function: 'nullptr' }
      end
    end
  end

  module_function :abi_arguments, :abi_live_declarations, :abi_signature, :abi_slots
end
