import 'package:flutter/widgets.dart';

import 'app/startup.dart';

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(AppStartup(arguments: arguments));
}
