import 'dart:io';

Future<void> main(List<String> args) async {
  final root = File.fromUri(Platform.script).parent.parent.path;
  final defines = [
    for (final line in File('$root/.env').readAsLinesSync())
      if (line.contains('=') && !line.startsWith('#')) ...[
        '--define=${line.trim()}',
      ],
  ];

  final executable = 'build/trainy_rpc${Platform.isWindows ? '.exe' : ''}';
  final command = switch (args) {
    ['run'] => ['run', ...defines, 'bin/trainy_rpc.dart'],
    [] => [
      'compile',
      'exe',
      ...defines,
      'bin/trainy_rpc.dart',
      '-o',
      executable,
    ],
    _ => throw ArgumentError('Usage: dart run tool/build.dart [run]'),
  };

  Directory('$root/build').createSync();
  ProcessSignal.sigint.watch().listen((_) => null);

  final process = await Process.start(
    Platform.resolvedExecutable,
    command,
    workingDirectory: root,
    mode: .inheritStdio,
  );
  exit(await process.exitCode);
}
