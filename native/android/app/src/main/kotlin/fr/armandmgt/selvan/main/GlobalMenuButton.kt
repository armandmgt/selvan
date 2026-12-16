package fr.armandmgt.selvan.main

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import fr.armandmgt.selvan.R
import fr.armandmgt.selvan.ui.theme.SelvanTheme

/** The app-drawn "⋯" on the tab roots: a button opening [GlobalMenuItem]s. */
@Composable
fun GlobalMenuButton(onSelect: (GlobalMenuItem) -> Unit) {
    SelvanTheme {
        var open by remember { mutableStateOf(false) }
        Box(Modifier.windowInsetsPadding(WindowInsets.statusBars).padding(end = 4.dp)) {
            val description = stringResource(R.string.menu_open)
            IconButton(onClick = { open = true }, modifier = Modifier.semantics { contentDescription = description }) {
                Text("⋯", style = MaterialTheme.typography.headlineMedium)
            }
            DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
                GlobalMenuItem.entries.forEach { item ->
                    DropdownMenuItem(
                        text = { Text(item.label) },
                        onClick = {
                            open = false
                            onSelect(item)
                        },
                    )
                }
            }
        }
    }
}
