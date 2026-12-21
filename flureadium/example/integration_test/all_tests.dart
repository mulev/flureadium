// Every integration suite. The only aggregator for a device run: what an
// environment cannot support is excluded with `--exclude-tags`, not by
// leaving an import out.
//
// A file omitted from a list is invisible — nothing fails, the tests just
// never run. That is how the whole audiobook group went unrun in Android CI
// (flureadium-29l). Tags put the requirement in the test that has it, so a
// new file is included by default and can only be skipped by saying why.
//
// Tags in use, both applied to groups rather than as library-level `@Tags`,
// which the runner ignores once a file is imported rather than executed:
//   native  — needs a real audio or TTS engine
//   network — needs the public internet
//
import 'package:integration_test/integration_test.dart';

import 'launch_test.dart' as launch;
import 'audiobook_test.dart' as audiobook;
import 'audiobook_host_test.dart' as audiobook_host;
import 'cbz_test.dart' as cbz;
import 'decoration_contract_test.dart' as decoration_contract;
import 'divina_test.dart' as divina;
import 'epub_test.dart' as epub;
import 'epub_navigation_test.dart' as epub_navigation;
import 'epub_tts_test.dart' as epub_tts;
import 'error_handling_test.dart' as error_handling;
import 'pdf_test.dart' as pdf;
import 'webpub_test.dart' as webpub;
import 'car_transport_test.dart' as car_transport;
import 'car_head_unit_test.dart' as car_head_unit;
import 'text_locator_test.dart' as text_locator;
import 'tap_test.dart' as tap;
import 'edge_strip_tap_test.dart' as edge_strip_tap;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  launch.main();
  cbz.main();
  pdf.main();
  divina.main();
  audiobook_host.main();
  audiobook.main();
  epub.main();
  epub_navigation.main();
  decoration_contract.main();
  epub_tts.main();
  error_handling.main();
  webpub.main();
  car_transport.main();
  car_head_unit.main();
  text_locator.main();
  tap.main();
  edge_strip_tap.main();
}
