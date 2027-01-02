package com.xorvo.cheers

import com.xorvo.cheers.ui.QueueSwipe
import org.junit.Assert.assertEquals
import org.junit.Test

class QueueSwipeTests {
  private fun layout(side: QueueSwipe.Side? = null) =
    QueueSwipe(width = 390f, action = 86f, initial = side)

  @Test
  fun shortDragRevealsAndLongDragCommitsOnlyOnTheLeadingSide() {
    val row = layout()
    assertEquals(QueueSwipe.Result.Close, row.release(20f, velocity = 0f))
    assertEquals(QueueSwipe.Result.RevealSide(QueueSwipe.Side.LEADING), row.release(70f, velocity = 0f))
    assertEquals(
      QueueSwipe.Result.RevealSide(QueueSwipe.Side.LEADING),
      row.release(row.threshold - 1f, velocity = 1400f),
    )
    assertEquals(QueueSwipe.Result.Commit, row.release(row.threshold, velocity = 0f))
    assertEquals(
      QueueSwipe.Result.RevealSide(QueueSwipe.Side.TRAILING),
      row.release(-300f, velocity = -1400f),
    )
    assertEquals(-172f, row.offset(-500f), 0.01f)
  }

  @Test
  fun closingOptionsCannotDismissEvenWithAnOvershoot() {
    val row = layout(QueueSwipe.Side.TRAILING)
    assertEquals(-172f, row.offset(0f), 0.01f)
    assertEquals(QueueSwipe.Result.Close, row.release(480f, velocity = 1900f))
    assertEquals(QueueSwipe.Result.RevealSide(QueueSwipe.Side.TRAILING), row.release(10f, velocity = 0f))
  }

  @Test
  fun revealedDismissButtonCanBeClosedOrPulledFarther() {
    val row = layout(QueueSwipe.Side.LEADING)
    assertEquals(86f, row.offset(0f), 0.01f)
    assertEquals(QueueSwipe.Result.Close, row.release(-160f, velocity = -1200f))
    assertEquals(QueueSwipe.Result.RevealSide(QueueSwipe.Side.LEADING), row.release(10f, velocity = 0f))
    assertEquals(QueueSwipe.Result.Commit, row.release(100f, velocity = 0f))
  }

  @Test
  fun flickCanRevealButCannotCommitWithoutTravel() {
    val row = layout()
    assertEquals(QueueSwipe.Result.RevealSide(QueueSwipe.Side.TRAILING), row.release(-30f, velocity = -1000f))
    assertEquals(QueueSwipe.Result.RevealSide(QueueSwipe.Side.LEADING), row.release(30f, velocity = 1000f))
    assertEquals(QueueSwipe.Result.Close, row.release(0f, velocity = 1000f))
  }

  @Test
  fun largeTextLeavesRoomToRevealBeforeCommitting() {
    val row = QueueSwipe(width = 390f, action = 132f, initial = null)
    assertEquals(198f, row.threshold, 0.01f)
    assertEquals(QueueSwipe.Result.RevealSide(QueueSwipe.Side.LEADING), row.release(150f, velocity = 0f))
    assertEquals(QueueSwipe.Result.Commit, row.release(198f, velocity = 0f))
    assertEquals(-264f, row.offset(-390f), 0.01f)
  }
}
