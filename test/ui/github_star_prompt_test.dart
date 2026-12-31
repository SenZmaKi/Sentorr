import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/ui/components/github_star_prompt.dart';

void main() {
  test(
    'the third launch shows the prompt and later launches skip it',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/github_star_prompt.json');

      Future<bool> launch() =>
          recordGithubStarPromptLaunch(JsonFileStore(file));

      expect(await launch(), isFalse);
      expect(await launch(), isFalse);
      expect(await launch(), isTrue);
      expect(await launch(), isFalse);
    },
  );
}
