package com.ruboto.android11.test;

import org.jruby.embed.LocalContextScope;
import org.jruby.embed.LocalVariableBehavior;
import org.jruby.embed.ScriptingContainer;
import org.junit.Test;

import java.io.File;
import java.io.FileInputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Arrays;
import java.util.List;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class RubotoJRubyVerificationTest {

    private File resolveResourcesDir() {
        File direct = new File("src/main/resources");
        if (direct.isDirectory()) {
            return direct;
        }
        File fromRoot = new File("app/src/main/resources");
        if (fromRoot.isDirectory()) {
            return fromRoot;
        }
        throw new IllegalStateException("Cannot locate app/src/main/resources from " + new File(".").getAbsolutePath());
    }

    private File resolveProjectRoot() {
        File rubyTests = new File("test/ruby/run_tests.rb");
        if (rubyTests.isFile()) {
            return new File(".");
        }
        File parentRubyTests = new File("../test/ruby/run_tests.rb");
        if (parentRubyTests.isFile()) {
            return new File("..");
        }
        throw new IllegalStateException("Cannot locate project root from " + new File(".").getAbsolutePath());
    }

    @Test
    public void verifyApplicationIdMatchesTargetPackage() {
        assertEquals("com.ruboto.android11.test", BuildConfig.APPLICATION_ID);
    }

    @Test
    public void verifyNoKotlinSourceFilesExistInApp() {
        File srcMain = new File(resolveResourcesDir().getParentFile().getAbsolutePath());
        assertFalse("Kotlin directory must not exist", new File(srcMain, "kotlin").exists());
        assertFalse("Kotlin files must not exist", containsFilesWithExtension(srcMain, ".kt"));
    }

    private ScriptingContainer newAndroidCompatibleContainer() {
        System.setProperty("jruby.compile.mode", "OFF");
        System.setProperty("jruby.compile.invokedynamic", "false");
        System.setProperty("jruby.fiber.vthread", "false");
        System.setProperty("jruby.invokedynamic.handles", "true");
        ScriptingContainer container = new ScriptingContainer(
                LocalContextScope.SINGLETON,
                LocalVariableBehavior.TRANSIENT
        );
        container.setCompileMode(org.jruby.RubyInstanceConfig.CompileMode.OFF);
        return container;
    }

    @Test
    public void verifyAllRubyScriptsParseCleanlyInJRuby10() throws Exception {
        File resourcesDir = resolveResourcesDir();
        List<String> scripts = Arrays.asList(
                "environment.rb",
                "app_metrics.rb",
                "ui_theme.rb",
                "ruby_runtime_probe.rb",
                "database_manager.rb",
                "ruboto_ruby_test_activity.rb",
                "settings_activity.rb",
                "diagnostics_activity.rb",
                "section_status_activity.rb",
                "saved_records_activity.rb",
                "quick_add_dialogs.rb"
        );

        ScriptingContainer container = newAndroidCompatibleContainer();
        try {
            assertEquals(
                    org.jruby.RubyInstanceConfig.CompileMode.OFF,
                    container.getCompileMode()
            );
            for (String scriptName : scripts) {
                File scriptFile = new File(resourcesDir, scriptName);
                assertTrue("Missing Ruby script: " + scriptFile.getPath(), scriptFile.isFile());
                try (FileInputStream fis = new FileInputStream(scriptFile)) {
                    container.parse(fis, scriptFile.getName());
                }
            }
        } finally {
            container.terminate();
        }
    }

    @Test
    public void verifyRubySuiteExecutesInsideEmbeddedJRuby() throws Exception {
        File root = resolveProjectRoot();
        File suiteFile = new File(root, "test/ruby/run_tests.rb");
        assertTrue("Missing Ruby test suite: " + suiteFile.getPath(), suiteFile.isFile());

        ScriptingContainer container = newAndroidCompatibleContainer();
        try {
            byte[] bytes = Files.readAllBytes(suiteFile.toPath());
            String code = new String(bytes, StandardCharsets.UTF_8);
            container.setScriptFilename(suiteFile.getAbsolutePath());
            container.runScriptlet(code);
        } finally {
            container.terminate();
        }
    }

    private boolean containsFilesWithExtension(File dir, String ext) {
        File[] files = dir.listFiles();
        if (files == null) {
            return false;
        }
        for (File file : files) {
            if (file.isDirectory() && containsFilesWithExtension(file, ext)) {
                return true;
            }
            if (file.isFile() && file.getName().endsWith(ext)) {
                return true;
            }
        }
        return false;
    }
}
