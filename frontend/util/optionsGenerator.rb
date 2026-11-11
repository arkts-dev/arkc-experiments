require_relative '../../runtime/templates/common.rb'
# Keep command-line spellings while generating language-neutral C++ enum names.
module FrontendOptionNames
  def snakecase
    super.sub(/\Aets_/, '')
  end
end
String.prepend(FrontendOptionNames)
