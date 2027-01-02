# Keep kotlinx.serialization models
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.AnnotationsKt
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class kotlinx.serialization.json.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class com.xorvo.cheers.**$$serializer { *; }
-keepclassmembers class com.xorvo.cheers.** {
    *** Companion;
}
-keepclasseswithmembers class com.xorvo.cheers.** {
    kotlinx.serialization.KSerializer serializer(...);
}
