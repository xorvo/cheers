package com.xorvo.cheers.data

/**
 * Keep the sender's text intact. Only literal HTTP(S) web addresses become interactive,
 * so a bare domain, phone number or arbitrary Markdown label cannot launch an app.
 * Mirrors ios/App/NotificationContent.swift.
 */
data class LinkSpan(
  val start: Int,
  val end: Int,
  val url: String,
)

data class LinkedText(
  val text: String,
  val spans: List<LinkSpan>,
)

data class NotificationContent(
  val title: LinkedText,
  val subtitle: LinkedText?,
  val message: LinkedText,
  val links: List<String>,
) {
  companion object {
    // Matches literal http:// or https:// tokens bounded by whitespace or angle/quote delimiters.
    private val rawUrlRegex = Regex("""https?://[^\s<>"']+""", RegexOption.IGNORE_CASE)
    private val trailingTrimChars = setOf('.', ',', ';', ':', '!', '?', '\'', '"')

    // The sending CLI defaults the title to "Cheers". A queue of identical
    // titles would conceal the actual messages.
    fun headline(row: SharedItem): String {
      val useMessage = row.title.isEmpty() || row.title == "Cheers" || row.title == row.source
      val sourceText = if (useMessage && row.message.isNotEmpty()) row.message else row.title
      return preview(sourceText)
    }

    fun preview(text: String): String {
      if (!text.contains("http", ignoreCase = true)) return text
      val matches = detect(text)
      if (matches.isEmpty()) return text
      val sb = StringBuilder(text)
      for (span in matches.asReversed()) {
        val host = SharedWebLink.hostOf(span.url) ?: continue
        sb.replace(span.start, span.end, host)
      }
      return sb.toString()
    }

    fun hasLink(item: SharedItem): Boolean {
      if (SharedWebLink.parse(item.url) != null) return true
      val fields = listOfNotNull(item.title, item.subtitle, item.message)
      if (fields.none { it.contains("http", ignoreCase = true) }) return false
      return from(item).links.isNotEmpty()
    }

    fun from(item: SharedItem): NotificationContent {
      val destinations = mutableListOf<String>()
      val seen = HashSet<String>()
      fun add(url: String) {
        if (seen.add(url)) destinations.add(url)
      }
      SharedWebLink.parse(item.url)?.let(::add)

      fun linkify(text: String): LinkedText {
        val spans = detect(text)
        spans.forEach { add(it.url) }
        return LinkedText(text, spans)
      }

      return NotificationContent(
        title = linkify(item.title),
        subtitle = item.subtitle?.let(::linkify),
        message = linkify(item.message),
        links = destinations,
      )
    }

    private fun detect(text: String): List<LinkSpan> {
      if (!text.contains("http", ignoreCase = true)) return emptyList()
      val spans = mutableListOf<LinkSpan>()
      for (match in rawUrlRegex.findAll(text)) {
        val start = match.range.first
        var end = match.range.last + 1
        // Strip unmatched trailing punctuation/brackets (e.g. "(https://example.com).").
        while (end > start) {
          val last = text[end - 1]
          val candidate = text.substring(start, end)
          val shouldTrim = when {
            last in trailingTrimChars -> true
            last == ')' && candidate.count { it == ')' } > candidate.count { it == '(' } -> true
            last == ']' && candidate.count { it == ']' } > candidate.count { it == '[' } -> true
            last == '}' && candidate.count { it == '}' } > candidate.count { it == '{' } -> true
            else -> false
          }
          if (shouldTrim) end-- else break
        }
        val literal = text.substring(start, end)
        val parsed = SharedWebLink.parse(literal) ?: continue
        spans.add(LinkSpan(start = start, end = end, url = parsed))
      }
      return spans
    }
  }
}
