module Jade
  module Formatter
    module Uses
      extend self
      extend Helper

      def format(node, indent:, source:)
        node => AST::Uses(names:)

        inline = "uses #{format_names(names)}"

        if too_long?(inline, indent) || names.any? { commented?(it, last: names.last) }
          [
            'uses'.then(&and_indent(indent)),
            format_multi(names, indent + 1, source:),
          ].join("\n")
        else
          [
            inline.then(&and_indent(indent)),
            *names.last&.then { format_trailing_comment(it) },
          ].join
        end
      end

      private

      def format_names(names)
        names
          .map { format_name(it) }
          .then { it.empty? ? '()' : it.join(', ') }
      end

      def format_name(name)
        CapabilityName.format(name, indent: 0, source: nil)
      end

      def commented?(name, last:)
        name.leading_comments.any? || (name.trailing_comments.any? && name != last)
      end

      def format_multi(names, indent, source:)
        names
          .map do |name|
            [
              format_leading_comments(name, indent, source),
              "#{format_name(name)}#{',' unless name == names.last}".then(&and_indent(indent)),
              format_trailing_comment(name),
            ].join
          end
          .join("\n")
      end
    end
  end
end
