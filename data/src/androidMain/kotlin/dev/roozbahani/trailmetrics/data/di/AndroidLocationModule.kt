package dev.roozbahani.trailmetrics.data.di

import android.content.Context
import android.hardware.SensorManager
import android.hardware.display.DisplayManager
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationServices
import dev.roozbahani.trailmetrics.data.location.AndroidCompassRepositoryImpl
import dev.roozbahani.trailmetrics.data.location.AndroidLocationRepositoryImpl
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.util.Clock
import org.koin.dsl.module

val androidLocationModule = module {
    single<FusedLocationProviderClient> {
        LocationServices.getFusedLocationProviderClient(get<Context>())
    }
    single<LocationRepository> {
        AndroidLocationRepositoryImpl(get())
    }
    single<CompassRepository> {
        AndroidCompassRepositoryImpl(
            sensorManager = checkNotNull(get<Context>().getSystemService(SensorManager::class.java)) {
                "Every Android device has the sensor service"
            },
            displayManager = checkNotNull(get<Context>().getSystemService(DisplayManager::class.java)) {
                "Every Android device has the display service"
            },
            clock = get<Clock>()
        )
    }
}
