import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

const _library = 'labwright_rsrc';
const _project = 'labwright_rsrc.gpr';
const _implementationDefine = 'implementation';
const _optimizeDefine = 'optimize';
const _defaultOptimize = 'release';
const _optimizeModes = {'release', 'checked'};
const _codecDefine = 'codec';
const _defaultCodec = 'zlib';
const _codecs = {'zlib', 'libdeflate'};
const _gprbuild = 'gprbuild';
const _alire = 'alr';
const _alireExec = ['-n', 'exec', '--'];
const _sourceFolders = ['src/', 'c/'];
const _projectFiles = [_project, 'spark.adc', '../labwright_rsrc.h'];

Future<ProcessResult?> _start(String executable, List<String> arguments, Directory source) async {
  try {
    return await Process.run(executable, arguments, workingDirectory: source.path);
  } on ProcessException {
    return null;
  }
}

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final library = code.targetOS.dylibFileName(_library);
    if (input.userDefines.path(_implementationDefine) case final implementation?) {
      final prebuilt = Directory.fromUri(implementation).uri.resolve(library);
      if (!File.fromUri(prebuilt).existsSync()) {
        throw StateError(
          'the `$_implementationDefine` user-define of labwright_rsrc_parse names ${implementation.toFilePath()}, '
          'which holds no $library',
        );
      }
      output.assets.code.add(
        CodeAsset(package: input.packageName, name: _library, linkMode: DynamicLoadingBundled(), file: prebuilt),
      );
      output.dependencies.add(prebuilt);
      return;
    }
    final optimize = input.userDefines[_optimizeDefine] as String? ?? _defaultOptimize;
    if (!_optimizeModes.contains(optimize)) {
      throw ArgumentError.value(optimize, _optimizeDefine, 'not one of ${_optimizeModes.join(', ')}');
    }
    final codec = input.userDefines[_codecDefine] as String? ?? _defaultCodec;
    if (!_codecs.contains(codec)) {
      throw ArgumentError.value(codec, _codecDefine, 'not one of ${_codecs.join(', ')}');
    }
    if (code.targetOS != OS.current || code.targetArchitecture != Architecture.current) {
      throw UnsupportedError(
        'labwright_rsrc_parse builds its parser with the native GNAT toolchain, which targets '
        '${OS.current} on ${Architecture.current}, not ${code.targetOS} on ${code.targetArchitecture}. '
        'Name a directory holding a prebuilt $library in the `$_implementationDefine` user-define of this package.',
      );
    }
    final source = Directory.fromUri(input.packageRoot.resolve('native/spark/'));
    final tree = input.outputDirectoryShared.resolve('spark/');
    final arguments = [
      '-q',
      '-j0',
      '-P',
      _project,
      '-XLW_MODE=$optimize',
      '-XLW_CODEC=$codec',
      '--relocate-build-tree=${tree.toFilePath()}',
    ];
    var command = [_gprbuild, ...arguments];
    var result = await _start(command.first, arguments, source);
    if (result == null) {
      command = [_alire, ..._alireExec, ...command];
      result = await _start(command.first, command.sublist(1), source);
    }
    if (result == null) {
      throw StateError(
        'labwright_rsrc_parse builds its parser with GNAT and neither `$_gprbuild` nor `$_alire` started. '
        'Put the `gprbuild` and `gnat_native` of ${source.path}alire.toml on PATH, or install Alire.',
      );
    }
    if (result.exitCode != 0) {
      throw StateError(
        '`${command.join(' ')}` failed in ${source.path}:\n${result.stdout}\n${result.stderr}',
      );
    }
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: _library,
        linkMode: DynamicLoadingBundled(),
        file: tree.resolve('lib/${codec == _defaultCodec ? optimize : '$optimize-$codec'}/').resolve(library),
      ),
    );
    output.dependencies.addAll([
      for (final file in _projectFiles) source.uri.resolve(file),
      for (final folder in _sourceFolders)
        for (final entity in Directory.fromUri(source.uri.resolve(folder)).listSync(recursive: true))
          if (entity is File) entity.uri,
    ]);
  });
}
