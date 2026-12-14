import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

abstract interface class IpcPipe {
  static Future<IpcPipe> open() =>
      Platform.isWindows ? _WindowsPipe.open() : _UnixPipe.open();

  Future<void> send(Uint8List frame);

  Future<void> close();
}

class _UnixPipe implements IpcPipe {
  _UnixPipe(this._socket) {
    _socket.listen((_) {
      _reply?.complete();
      _reply = null;
    });
  }

  final Socket _socket;
  Completer<void>? _reply;

  static Future<IpcPipe> open() async {
    final directory =
        Platform.environment['XDG_RUNTIME_DIR'] ??
        Platform.environment['TMPDIR'] ??
        '/tmp';
    final address = InternetAddress('$directory/discord-ipc-0', type: .unix);
    return _UnixPipe(await Socket.connect(address, 0));
  }

  @override
  Future<void> send(Uint8List frame) {
    final reply = _reply ??= Completer<void>();
    _socket.add(frame);
    return reply.future;
  }

  @override
  Future<void> close() => _socket.close();
}

class _WindowsPipe implements IpcPipe {
  _WindowsPipe(this._handle);

  final HANDLE _handle;

  static Future<IpcPipe> open() async {
    final path = r'\\.\pipe\discord-ipc-0'.toNativeUtf16();
    try {
      final result = CreateFile(
        PCWSTR(path),
        GENERIC_READ | GENERIC_WRITE,
        FILE_SHARE_NONE,
        null,
        OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL,
        null,
      );
      if (result.value == INVALID_HANDLE_VALUE) {
        throw const FileSystemException(
          'Discord is not running',
          r'\\.\pipe\discord-ipc-0',
        );
      }
      return _WindowsPipe(result.value);
    } finally {
      malloc.free(path);
    }
  }

  @override
  Future<void> send(Uint8List frame) async {
    _write(frame);
    final header = _read(8);
    _read(ByteData.sublistView(header).getUint32(4, .little));
  }

  @override
  Future<void> close() async => CloseHandle(_handle);

  void _write(Uint8List bytes) {
    final buffer = malloc<Uint8>(bytes.length);
    final written = malloc<Uint32>();
    try {
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      final result = WriteFile(_handle, buffer, bytes.length, written, null);
      if (!result.value || written.value != bytes.length) {
        throw const FileSystemException('Could not write to Discord');
      }
    } finally {
      malloc
        ..free(buffer)
        ..free(written);
    }
  }

  Uint8List _read(int length) {
    final bytes = Uint8List(length);
    final buffer = malloc<Uint8>(length == 0 ? 1 : length);
    final read = malloc<Uint32>();
    try {
      var offset = 0;
      while (offset < length) {
        final result = ReadFile(
          _handle,
          buffer + offset,
          length - offset,
          read,
          null,
        );
        if (!result.value || read.value == 0) {
          throw const FileSystemException('Discord closed the connection');
        }
        offset += read.value;
      }

      bytes.setAll(0, buffer.asTypedList(length));
      return bytes;
    } finally {
      malloc
        ..free(buffer)
        ..free(read);
    }
  }
}
