// The English speech pack (#437): Parakeet v3 int8 through sherpa-onnx, 672 MB, as a Play Asset Delivery pack.
// Install-time by default (a phone from Google Play can caption at once); -Pseal.englishDelivery=on-demand|fast-follow
// builds the same pack for download, which is how the download path is proven with bundletool --local-testing.
// The model files never enter the repo: stagePack copies them from PARAKEET_PACK (env.sh) and checks every byte against
// the committed pack.json (scripts/models/packs/), so a bundle can't carry a file the app would refuse.
import java.security.MessageDigest

plugins { id("com.android.asset-pack") }

val packId = "speech_parakeet_v3_int8_v1"
val delivery = providers.gradleProperty("seal.englishDelivery").orElse("install-time").get()
require(delivery in listOf("install-time", "fast-follow", "on-demand")) { "seal.englishDelivery: $delivery" }

assetPack {
    packName.set(packId)
    dynamicDelivery { deliveryType.set(delivery) }
}

val manifestFile = rootProject.file("../scripts/models/packs/$packId.pack.json")
val sourceDir = providers.environmentVariable("PARAKEET_PACK")
    .orElse("/Volumes/MARVIN-Cold/cache/seal-engines/europe/models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8")
val outDir = layout.projectDirectory.dir("src/main/assets/$packId")

@Suppress("UNCHECKED_CAST")
fun packFiles(): List<Map<String, Any>> =
    ((groovy.json.JsonSlurper().parse(manifestFile) as Map<String, Any>)["builds"] as Map<String, Any>)["onnx"] as List<Map<String, Any>>

val stagePack = tasks.register("stagePack") {
    description = "Copies the speech pack's files in and checks them against pack.json"
    inputs.file(manifestFile)
    inputs.property("source", sourceDir)
    outputs.dir(outDir)
    doLast {
        val out = outDir.asFile
        val files = packFiles()
        val keep = files.map { it["path"] as String }.toSet() + "pack.json"
        out.mkdirs()
        out.walkBottomUp().filter { it.isFile && it.relativeTo(out).invariantSeparatorsPath !in keep }.forEach { it.delete() }
        manifestFile.copyTo(File(out, "pack.json"), overwrite = true)
        for (f in files) {
            val path = f["path"] as String
            val from = File(sourceDir.get(), path)
            if (!from.isFile) throw GradleException("Speech pack file missing: $from (set PARAKEET_PACK, see android/README.md)")
            val to = File(out, path)
            if (!to.isFile || to.length() != from.length() || to.lastModified() < from.lastModified()) from.copyTo(to, overwrite = true)
            val md = MessageDigest.getInstance("SHA-256")
            to.inputStream().use { s -> val b = ByteArray(1 shl 20); while (true) { val n = s.read(b); if (n < 0) break; md.update(b, 0, n) } }
            val sha = md.digest().joinToString("") { "%02x".format(it) }
            if (sha != f["sha256"] || to.length() != (f["size"] as Number).toLong())
                throw GradleException("$path does not match pack.json (sha256 $sha, ${to.length()} bytes): refusing to pack it")
        }
        logger.lifecycle("Speech pack $packId: ${files.size} files checked, ${files.sumOf { (it["size"] as Number).toLong() }} bytes, $delivery")
    }
}
tasks.configureEach { if (name != "stagePack" && !name.startsWith("clean")) dependsOn(stagePack) }
