plugins {
  alias(libs.plugins.android.application)
}

android {
  namespace = "com.ruboto.android11.test"
  compileSdk = 36

  defaultConfig {
    applicationId = "com.ruboto.android11.test"
    minSdk = 30
    targetSdk = 30
    val propVersionCode = providers.gradleProperty("appVersionCode").orNull?.toIntOrNull()
    val ciRunNumber = providers.environmentVariable("GITHUB_RUN_NUMBER").orNull?.toIntOrNull()
    versionCode = propVersionCode ?: ciRunNumber ?: 1
    versionName = providers.gradleProperty("appVersionName").orNull
      ?: if (ciRunNumber != null) "1.0.$ciRunNumber" else "1.0"
    multiDexEnabled = true
    testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
  }

  // Do not remove or modify these signingConfigs. They are necessary for building, installing,
  // and updating Android apps in AI Studio.
  signingConfigs {
    create("release") {
      val keystorePath = System.getenv("KEYSTORE_PATH") ?: "${rootDir}/my-upload-key.jks"
      storeFile = file(keystorePath)
      storePassword = System.getenv("STORE_PASSWORD")
      keyAlias = "upload"
      keyPassword = System.getenv("KEY_PASSWORD")
    }
    create("debugConfig") {
      storeFile = file("${rootDir}/debug.keystore")
      storePassword = "android"
      keyAlias = "androiddebugkey"
      keyPassword = "android"
    }
  }

  buildTypes {
    release {
      isCrunchPngs = false
      isMinifyEnabled = false
      proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
      // Do not remove or modify this signingConfig assignment. It is necessary for Android apps in
      // AI Studio.
      signingConfig = signingConfigs.getByName("release")
    }
    debug {
      // Do not remove or modify this signingConfig assignment. It is necessary for Android apps in
      // AI Studio.
      signingConfig = signingConfigs.getByName("debugConfig")
    }
  }

  compileOptions {
    isCoreLibraryDesugaringEnabled = true
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
  }

  buildFeatures {
    buildConfig = true
  }

  sourceSets {
    named("main") {
      java.setSrcDirs(listOf("src/main/java"))
      resources.setSrcDirs(listOf("src/main/resources"))
    }
  }

  packaging {
    resources {
      excludes += listOf(
        "META-INF/*.SF",
        "META-INF/*.DSA",
        "META-INF/*.RSA",
        "META-INF/LICENSE",
        "META-INF/LICENSE.txt",
        "META-INF/NOTICE",
        "META-INF/NOTICE.txt",
        "META-INF/INDEX.LIST",
        "META-INF/MANIFEST.MF",
        "META-INF/maven/**",
        "META-INF/services/javax.script.ScriptEngineFactory",
        "META-INF/jruby.home/bin/**",
        "META-INF/jruby.home/lib/ruby/gems/**",
        "META-INF/jruby.home/lib/ruby/stdlib/org/bouncycastle/**",
        "META-INF/jruby.home/lib/ruby/stdlib/rubygems/**",
        "META-INF/jruby.home/lib/ruby/stdlib/rubygems.rb",
        "META-INF/jruby.home/lib/ruby/stdlib/bundler/**",
        "META-INF/jruby.home/lib/ruby/stdlib/bundler.rb",
        "META-INF/jruby.home/lib/ruby/stdlib/jopenssl.jar",
        "META-INF/jruby.home/lib/ruby/stdlib/jline/**",
        "META-INF/jruby.home/lib/ruby/stdlib/libfixposix/**",
        "META-INF/jruby.home/lib/ruby/stdlib/ffi/**",
        "META-INF/jruby.home/lib/ruby/stdlib/syntax_suggest/**"
      )
    }
  }

  dependenciesInfo {
    includeInApk = false
    includeInBundle = true
  }
}

dependencies {
  coreLibraryDesugaring(libs.desugar.jdk.libs.nio)
  implementation(fileTree(mapOf("dir" to "../libs", "include" to listOf("*.jar"))))
  testImplementation(libs.junit)
  androidTestImplementation("androidx.test:runner:1.6.2")
  androidTestImplementation("androidx.test.ext:junit:1.2.1")
}
