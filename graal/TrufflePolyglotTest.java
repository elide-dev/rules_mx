// The generated factory has package visibility in the upstream Polyglot project.
package com.oracle.truffle.polyglot.isolate;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertThrows;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Objects;
import java.util.ServiceLoader;
import org.graalvm.polyglot.impl.AbstractPolyglotImpl;
import org.junit.Test;

public class TrufflePolyglotTest {
    @Test
    public void generatedFactoryDistinguishesContextAndFileSystemServices() {
        assertNotEquals(PolyglotIsolateForeignFactoryGen.lookupServiceId(ForeignContextDispatch.class),
                        PolyglotIsolateForeignFactoryGen.lookupServiceId(ForeignFileSystem.class));
        assertThrows(IllegalArgumentException.class, () -> PolyglotIsolateForeignFactoryGen.lookupServiceId(String.class));
    }

    @Test
    public void discoversTruffleImplementationAndReadsPackagedVersion() throws IOException {
        var provider = ServiceLoader.load(AbstractPolyglotImpl.class).findFirst().orElseThrow();
        assertEquals("com.oracle.truffle.polyglot.PolyglotImpl", provider.getClass().getName());
        // The same target tests multiple Graal branches. Compare independently packaged versions.
        try (var version = AbstractPolyglotImpl.class.getResourceAsStream("/META-INF/graalvm/org.graalvm.polyglot/version")) {
            String sdkVersion = new String(Objects.requireNonNull(version).readAllBytes(), StandardCharsets.UTF_8).strip();
            assertEquals(sdkVersion, provider.getTruffleVersion());
        }
    }
}
