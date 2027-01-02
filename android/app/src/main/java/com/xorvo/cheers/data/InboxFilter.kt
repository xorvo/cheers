package com.xorvo.cheers.data

import java.text.Collator
import java.util.Locale

sealed interface InboxFilter {
  data object All : InboxFilter
  data object Unread : InboxFilter
  data object Attention : InboxFilter
  data object Saved : InboxFilter
  data object Dismissed : InboxFilter
  data class Device(val id: String, val name: String) : InboxFilter
  data class Source(val name: String) : InboxFilter

  val title: String
    get() = when (this) {
      All -> "All"
      Unread -> "Unread"
      Attention -> "Attention"
      Saved -> "Saved"
      Dismissed -> "Dismissed"
      is Device -> name
      is Source -> name
    }

  val category: String?
    get() = when (this) {
      is Device -> "Device"
      is Source -> "Source"
      else -> null
    }

  fun includes(item: SharedItem): Boolean = when (this) {
    All, Dismissed -> true
    Unread -> !item.read
    Attention -> item.attention && !item.read
    Saved -> item.pinned
    is Source -> item.source == name
    is Device -> item.deviceID == id
  }

  fun rows(
    items: List<SharedItem>,
    dismissed: Set<String>,
    query: String = "",
  ): List<SharedItem> = items.filter { row ->
    if (dismissed.contains(row.id) != (this == Dismissed)) return@filter false
    if (!includes(row)) return@filter false
    if (query.isEmpty()) return@filter true
    listOf(row.title, row.subtitle, row.message, row.source, row.thread, row.deviceName, row.url)
      .any { it?.contains(query, ignoreCase = true) == true }
  }
}

/**
 * Count from the entire active queue, even while a filter is selected.
 * Devices can share a display name. Their stable identity is the server ID.
 */
class FilterChoices(active: List<SharedItem>) {
  data class Choice(
    val id: InboxFilter,
    val count: Int,
  )

  val all: Choice = Choice(InboxFilter.All, active.size)
  val devices: List<Choice>
  val sources: List<Choice>

  init {
    val devicesById = linkedMapOf<String, Choice>()
    val sourcesByName = linkedMapOf<String, Choice>()
    for (item in active) {
      val devId = item.deviceID
      if (devId != null) {
        val prev = devicesById[devId]
        devicesById[devId] = if (prev == null) {
          Choice(InboxFilter.Device(devId, item.deviceName ?: devId), 1)
        } else {
          prev.copy(count = prev.count + 1)
        }
      }
      if (item.source.isNotEmpty()) {
        val prev = sourcesByName[item.source]
        sourcesByName[item.source] = if (prev == null) {
          Choice(InboxFilter.Source(item.source), 1)
        } else {
          prev.copy(count = prev.count + 1)
        }
      }
    }
    val collator = Collator.getInstance(Locale.getDefault()).apply {
      strength = Collator.PRIMARY
    }
    fun sorted(map: Map<String, Choice>): List<Choice> =
      map.keys.sortedWith { a, b ->
        val titleCmp = collator.compare(map[a]!!.id.title, map[b]!!.id.title)
        if (titleCmp != 0) titleCmp else a.compareTo(b)
      }.mapNotNull { map[it] }

    devices = sorted(devicesById)
    sources = sorted(sourcesByName)
  }
}
