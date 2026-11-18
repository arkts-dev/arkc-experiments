require 'json'
module SourceNames
  NAMES = JSON.parse(File.read(File.join(__dir__, 'compat_names.json'))).freeze
  PUBLIC = NAMES.invert.freeze
  SYMBOLS = Regexp.union(NAMES.keys.reject { |name| %w[PrimitiveType ETSGLOBAL ETSSCRIPT].include?(name) }.sort_by { |name| -name.length })
  ENUM_MEMBER_NAMES = JSON.parse(File.read(File.join(__dir__, 'compat_enum_members.json'))).freeze
  ENUM_FLAGS = {
    'AstNodeType' => JSON.parse(File.read(File.join(__dir__, 'abi_ast_node_tags.json')))['tags'],
    'GlobalTypeId' => JSON.parse(File.read(File.join(__dir__, 'abi_type_tags.json')))['GlobalTypeId'],
    'TypeFlag' => JSON.parse(File.read(File.join(__dir__, 'abi_type_tags.json')))['TypeFlag']
  }.to_h do |enum_name, entries|
    members = ENUM_MEMBER_NAMES.fetch(enum_name, {})
    [enum_name, entries.to_h.keys.to_h { |name| [members.fetch(name) { NAMES.fetch(name, name) }, name] }]
  end.freeze
  def self.public_flag(enum_name, flag)
    ENUM_FLAGS.fetch(enum_name, {}).fetch(flag) { public_name(flag) }
  end
  def self.public_name(name)
    PUBLIC.fetch(name, name)
  end
  def self.source_symbol(name)
    name.gsub(SYMBOLS) { |part| NAMES.fetch(part) }.sub("ObjectFlagsConst", "GetObjectFlagsConst").sub("FunctionTypeIr", "FunctionType")
  end
end
