package com.greg.skitracker.features.safety

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Phone
import androidx.compose.material.icons.filled.PersonalInjury
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.greg.skitracker.app.container
import com.greg.skitracker.core.safety.EmergencyNumbers
import com.greg.skitracker.designsystem.AppCard
import com.greg.skitracker.designsystem.AppColors
import com.greg.skitracker.designsystem.Format
import com.greg.skitracker.designsystem.PrimaryButton
import com.greg.skitracker.designsystem.Radius
import com.greg.skitracker.designsystem.SecondaryButton
import com.greg.skitracker.designsystem.Spacing
import com.greg.skitracker.services.Notifications
import java.util.Locale

/** „Alles in Ordnung?“ nach einem wahrscheinlichen Sturz: Entwarnung, Notrufnummern, Standort (wie `FallAlertView.swift`). */
@Composable
fun FallAlertHost() {
    val context = LocalContext.current
    val c = context.container
    val live by c.tracking.live.collectAsState()
    val alert = live.fallAlert ?: return
    val lat = String.format(Locale.US, "%.5f", alert.coordinate.latitude)
    val lon = String.format(Locale.US, "%.5f", alert.coordinate.longitude)
    fun dismiss() {
        c.tracking.dismissFall()
        Notifications.clearFall(context)
    }
    Dialog(onDismissRequest = {}, properties = DialogProperties(dismissOnBackPress = false, dismissOnClickOutside = false)) {
        AppCard(radius = Radius.xl, padding = Spacing.xl) {
            Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(Spacing.m)) {
                Icon(Icons.Filled.PersonalInjury, null, Modifier.size(56.dp), tint = AppColors.danger)
                Text("Alles in Ordnung?", style = MaterialTheme.typography.headlineSmall, color = AppColors.textPrimary)
                Text(
                    "Um ${Format.time(alert.time)} hast du aus ${Format.speed(alert.speedBefore)} abrupt angehalten und dich danach kaum bewegt.",
                    textAlign = TextAlign.Center, color = AppColors.textSecondary,
                )
                PrimaryButton("Mir geht's gut", icon = Icons.Filled.Check) { dismiss() }
                for ((title, number) in EmergencyNumbers.all) {
                    SecondaryButton("$title $number", icon = Icons.Filled.Phone, tint = AppColors.danger) {
                        context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$number")))
                    }
                }
                SecondaryButton("Standort senden", icon = Icons.Filled.LocationOn) {
                    val text = "Mein Standort: $lat, $lon – https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=16/$lat/$lon"
                    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Standort senden"))
                }
                Text("Koordinaten: $lat, $lon", style = MaterialTheme.typography.bodySmall, color = AppColors.textSecondary, modifier = Modifier.padding(top = Spacing.xs))
            }
        }
    }
}
