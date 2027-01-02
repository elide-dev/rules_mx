package graal;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;

import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.Test;

public class SdkClasspathTest {
    @Test
    public void exposesVersionFilesAtTheirMxPaths() throws Exception {
        String version = Files.readString(Path.of(System.getProperty("test.sdk.version")));
        for (String artifact : new String[]{"org.graalvm.polyglot", "org.graalvm.maven.downloader"}) {
            String path = "/META-INF/graalvm/" + artifact + "/version";
            try (InputStream stream = SdkClasspathTest.class.getResourceAsStream(path)) {
                assertNotNull(path, stream);
                assertEquals(path, version, new String(stream.readAllBytes(), StandardCharsets.UTF_8));
            }
        }
    }
}
