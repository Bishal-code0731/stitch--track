/// Fills `{placeholder}` tokens in a WhatsApp/SMS template body; unknown tokens are left as-is.
String renderMessageTemplate(String body, Map<String, String> vars) {
  return body.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
    return vars[m.group(1)] ?? m.group(0)!;
  });
}
