package com.clipvault.android.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.clipvault.android.data.repository.ConnectionState

@Composable
fun ConnectionBadge(
    state: ConnectionState,
    modifier: Modifier = Modifier,
) {
    val (accentColor, label) = when (state) {
        is ConnectionState.Connected -> Color(0xFF16A34A) to "Connected"
        ConnectionState.Searching -> Color(0xFFF59E0B) to "Searching"
        ConnectionState.Disconnected -> Color(0xFFEF4444) to "Offline"
        ConnectionState.Unpaired -> Color(0xFF64748B) to "Unpaired"
    }

    Row(
        modifier = modifier
            .background(
                color = accentColor.copy(alpha = 0.12f),
                shape = RoundedCornerShape(999.dp),
            )
            .padding(horizontal = 10.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(
            modifier = Modifier
                .size(7.dp)
                .background(accentColor, CircleShape),
        )
        Text(
            text = label,
            style = MaterialTheme.typography.labelMedium,
            fontWeight = FontWeight.SemiBold,
            color = accentColor,
        )
    }
}
