import app.trainy.client.BackendRegistry
import io.github.oshai.kotlinlogging.KotlinLogging
import app.trainy.client.MobileClient
import app.trainy.types.APIRoute
import app.trainy.types.data.CanHaveSpeed
import app.trainy.types.data.CheckIn
import app.trainy.types.data.FeedCheckIn
import app.trainy.types.data.HasVehicleStatusReference
import app.trainy.types.data.VehicleLocation
import app.trainy.types.data.VehicleStatusError
import app.trainy.types.util.safeArrival
import app.trainy.types.util.safeDeparture
import app.trainy.types.util.safeRealArrival
import app.trainy.types.util.safeRealDeparture
import app.trainy.operator.client.HasVehicleStatus
import app.trainy.operator.client.SuppliesCoachSequence
import app.trainy.operator.client.operator.db.ris.risCrs
import app.trainy.types.data.Cancellable
import app.trainy.types.data.DBVehicleGroup
import app.trainy.types.data.ICEDescription
import app.trainy.types.data.JourneyDetails
import app.trainy.types.data.JourneyStop
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlin.math.roundToInt
import kotlin.time.Clock
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

private val logger = KotlinLogging.logger {}

var speed: Double? = null
var ride: FeedCheckIn? = null
var details: JourneyDetails? = null
var ice: ICEDescription? = null

suspend fun main() = coroutineScope {
    val auth = TrainyAuth.load()
    val client = MobileClient(
        initialToken = auth.tokens(),
        onTokenRefresh = { auth.save(it.refreshToken!!) }
    )

    val registry = BackendRegistry.initialize(client, untitled2Url = "https://untitled2.trainy.app")

    val discord = Discord.load()
    Runtime.getRuntime().addShutdownHook(Thread {
        runBlocking {
            try {
                discord.set(null)
            } catch (_: Exception) { }
        }
    })
    logger.info { "Running. Stop with Ctrl+C" }

    var lastJourneyUpdate: Instant? = null
    var positionJob: Job? = null
    while (true) {
        try {
            val active = findActiveCheckIn(client)

            if (active?.checkIn?.id != ride?.checkIn?.id) {
                val newDetails = active?.let {
                    registry.getBackend(it.checkIn.source)
                        .getJourneyDetails(it.checkIn.journeyId, withPolyLine = false)
                }

                positionJob?.cancel()
                speed = null
                ride = active
                details = newDetails
                lastJourneyUpdate = active?.let { Clock.System.now() }
                ice = null

                if (active != null && newDetails != null) {
                    logger.info { "Found check-in: ${active.displayName} to ${active.destination.station.name}" }
                    positionJob = launch {
                        watchPosition(registry, newDetails)
                    }
                    ice = fetchIceDescription(registry, active.checkIn, newDetails)
                }
            } else if (ride != null && lastJourneyUpdate != null && Clock.System.now() - lastJourneyUpdate > 5.minutes) {
                lastJourneyUpdate = Clock.System.now()
                details = registry.getBackend(ride!!.checkIn.source)
                    .getJourneyDetails(ride!!.checkIn.journeyId, withPolyLine = false)
            }
        } catch (e: Exception) {
            logger.warn { "Update failed: ${e.message}" }
        }

        redraw(discord)
        delay(15.seconds)
    }
}

fun getNextStop(): JourneyStop? {
    val now = Clock.System.now()
    return details?.stops
        ?.filter { (it as? Cancellable)?.canceled != true }
        ?.firstOrNull { (it.effectiveDeparture ?: it.effectiveArrival)?.let { it > now } == true }
}

suspend fun redraw(discord: Discord) {
    try {
        discord.set(ride?.let { activity(it, speed, ice) })
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        logger.warn { "Discord update failed: ${e.message}" }
    }
}

fun activity(ride: FeedCheckIn, speed: Double?, ice: ICEDescription?): Activity {
    val nextStop = getNextStop()
    val stopped = nextStop?.effectiveArrival?.let { it <= Clock.System.now() } == true
    val kmh = speed?.let { (it * 3.6).roundToInt() }
    val series = ice?.let { seriesAsset(it.vehicleClass) }

    val station = nextStop?.station?.name ?: ride.destination.station.name
    val nextStopText = if (stopped) "Stopped at $station" else "Next stop: $station"
    val delay = nextStop?.let { stop ->
        if (stopped) stop.realDepartureDate?.let { real -> stop.safeDeparture?.let { real - it } }
        else stop.realArrivalDate?.let { real -> stop.safeArrival?.let { real - it } }
    }?.inWholeMinutes?.takeIf { it != 0L }

    return Activity(
        name = ride.displayName,
        details = if (delay == null) nextStopText else "$nextStopText (${if (delay > 0) "+$delay" else "$delay"} min)",
        state = kmh?.let { if (ice != null) {
            "$it km/h (max ${ice.maxSpeed})"
        } else {
            "$it km/h"
        } },
        timestamps = (if (stopped) nextStop.effectiveDeparture else nextStop?.effectiveArrival)?.let { Timestamps(end = it.toEpochMilliseconds().toString()) },
        assets = series?.let {
            Assets(
                largeImage = it,
                largeText = if (ice.tzn.isEmpty()) "Series $it" else "Series $it, Tz ${ice.tzn}",
                smallImage = "trainy",
                smallText = "Checked in with Trainy",
            )
        },
    )
}

suspend fun fetchIceDescription(registry: BackendRegistry, checkIn: CheckIn, details: JourneyDetails): ICEDescription? {
    val operator = registry.getBackend(checkIn.source) as? SuppliesCoachSequence
    val sequence = operator?.fetchCoachSequence(details, details.stops.first())

    val groups = sequence?.groups?.filterIsInstance<DBVehicleGroup>().orEmpty()

    return groups.firstNotNullOfOrNull { it.iceDescription }
        ?: iceL.takeIf { groups.any { g -> g.vehicles.any { it.kind.vehicleClass.startsWith("R89") } } }
}

val iceL = ICEDescription(name = "ICE L", vehicleClass = "105", tzn = "", maxSpeed = 230, variant = null)

val highspeed = arrayOf("ICE", "IC")

suspend fun findActiveCheckIn(client: MobileClient): FeedCheckIn? {
    val now = Clock.System.now()
    return client.getFeed(APIRoute.FeedsRoute.FeedType.ME, 0)
        .items
        .asSequence()
        .flatMap { it.checkIns }
        .flatMap { it.checkIns }
        .filter { it.displayName.substringBefore(" ") in highspeed }
        .firstOrNull {
            val start = it.departure.safeRealDeparture ?: it.departure.safeDeparture
            val end = it.destination.safeRealArrival ?: it.destination.safeArrival ?: it.destination.safeDeparture
            start != null && end != null && start < now && end > now
        }
}

suspend fun watchPosition(registry: BackendRegistry, details: JourneyDetails) {
    val ref = (details as? HasVehicleStatusReference)?.vehicleStatusReference
        ?: return logger.info { "No live position for this ride" }
    val operator = registry.getBackend(ref.dataSource) as? HasVehicleStatus
        ?: return logger.warn { "No operator for ${ref.dataSource}" }

    operator.getVehicleStatus(ref).statuses.collect { status ->
        when (status) {
            is VehicleStatusError -> logger.warn { "Position error: ${status.errorMessage}" }
            is VehicleLocation -> speed = (status as? CanHaveSpeed)?.speed
            else -> logger.debug { "Position status: ${status.status}" }
        }
    }
}

val JourneyStop.effectiveDeparture: Instant?
    get() = realDepartureDate ?: safeDeparture


val JourneyStop.effectiveArrival: Instant?
    get() = realArrivalDate ?: safeArrival

fun seriesAsset(vehicleClass: String): String? =
    if ("Twindexx" in vehicleClass) "ic2"
    else vehicleClass.take(3).takeIf { it.length == 3 && it.all(Char::isDigit) }
