/// 开源许可数据（第三方组件清单与许可证原文）。
///
/// 清单与 pubspec 直接依赖保持一致：名称/版本取 pubspec.lock，
/// 许可证正文与版权行取自各依赖包仓库的 LICENSE 文件。
library;

/// 列表卡图标底与字母标记的配色组。
enum LicenseTone { mint, blue, amber, pink, purple, slate }

class LicenseEntry {
  const LicenseEntry({
    required this.id,
    required this.name,
    required this.version,
    required this.descKey,
    required this.mark,
    required this.tone,
    required this.license,
    required this.language,
    required this.source,
    required this.homepage,
    required this.copyright,
    required this.text,
  });

  final String id;
  final String name;
  final String version;
  final String descKey;
  final String mark;
  final LicenseTone tone;

  /// SPDX 标识（MIT / BSD-3-Clause 等）。
  final String license;
  final String language;
  final String source;
  final String homepage;
  final String copyright;

  /// 许可证全文（原始 LICENSE 文本）。
  final String text;

  /// 详情页徽标显示名：MIT → MIT License，其余保持 SPDX 标识。
  String get licenseLabel => license == 'MIT' ? 'MIT License' : license;

  /// 汇总胶囊分组：MIT / BSD / GPL / 原样。
  String get licenseFamily {
    if (license.startsWith('MIT')) return 'MIT';
    if (license.startsWith('BSD')) return 'BSD';
    if (license.startsWith('GPL')) return 'GPL';
    return license;
  }
}

abstract final class LicenseEntries {
  static const List<LicenseEntry> all = [
    LicenseEntry(
      id: 'media_kit',
      name: 'media_kit',
      version: '1.2.6',
      descKey: 'me.licenseDescMediaKit',
      mark: '▶',
      tone: LicenseTone.mint,
      license: 'MIT',
      language: 'Dart',
      source: 'pub.dev',
      homepage: 'https://github.com/media-kit/media-kit',
      copyright:
          'Copyright (c) 2021 & onwards Hitesh Kumar Saini <saini123hitesh@gmail.com>',
      text: r'''MIT License

Copyright (c) 2021 & onwards Hitesh Kumar Saini <saini123hitesh@gmail.com>

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''',
    ),
    LicenseEntry(
      id: 'drift',
      name: 'drift',
      version: '2.29.0',
      descKey: 'me.licenseDescDrift',
      mark: 'D',
      tone: LicenseTone.amber,
      license: 'MIT',
      language: 'Dart',
      source: 'pub.dev',
      homepage: 'https://github.com/simolus3/drift',
      copyright: 'Copyright (c) 2021 Simon Binder',
      text: r'''MIT License

Copyright (c) 2021 Simon Binder

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''',
    ),
    LicenseEntry(
      id: 'flutter_riverpod',
      name: 'flutter_riverpod',
      version: '3.5.0',
      descKey: 'me.licenseDescRiverpod',
      mark: 'R',
      tone: LicenseTone.purple,
      license: 'MIT',
      language: 'Dart',
      source: 'pub.dev',
      homepage: 'https://github.com/rrousselGit/riverpod',
      copyright: 'Copyright (c) 2020 Remi Rousselet',
      text: r'''MIT License

Copyright (c) 2020 Remi Rousselet

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''',
    ),
    LicenseEntry(
      id: 'go_router',
      name: 'go_router',
      version: '17.0.0',
      descKey: 'me.licenseDescGoRouter',
      mark: 'G',
      tone: LicenseTone.blue,
      license: 'BSD-3-Clause',
      language: 'Dart',
      source: 'pub.dev',
      homepage:
          'https://github.com/flutter/packages/tree/main/packages/go_router',
      copyright: 'Copyright 2013 The Flutter Authors',
      text: r'''Copyright 2013 The Flutter Authors

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.''',
    ),
    LicenseEntry(
      id: 'dio',
      name: 'dio',
      version: '5.11.1',
      descKey: 'me.licenseDescDio',
      mark: 'D',
      tone: LicenseTone.amber,
      license: 'MIT',
      language: 'Dart',
      source: 'pub.dev',
      homepage: 'https://github.com/cfug/dio',
      copyright: 'Copyright (c) 2018 Wen Du (wendux)',
      text: r'''MIT License

Copyright (c) 2018 Wen Du (wendux)
Copyright (c) 2022 The CFUG Team

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''',
    ),
    LicenseEntry(
      id: 'cached_network_image',
      name: 'cached_network_image',
      version: '3.4.1',
      descKey: 'me.licenseDescCachedNetworkImage',
      mark: 'C',
      tone: LicenseTone.pink,
      license: 'MIT',
      language: 'Dart',
      source: 'pub.dev',
      homepage: 'https://github.com/Baseflow/flutter_cached_network_image',
      copyright: 'Copyright (c) 2018 Rene Floor',
      text: r'''The MIT License (MIT)

Copyright (c) 2018 Rene Floor

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''',
    ),
    LicenseEntry(
      id: 'shared_preferences',
      name: 'shared_preferences',
      version: '2.5.3',
      descKey: 'me.licenseDescSharedPreferences',
      mark: 'S',
      tone: LicenseTone.blue,
      license: 'BSD-3-Clause',
      language: 'Dart',
      source: 'pub.dev',
      homepage:
          'https://github.com/flutter/packages/tree/main/packages/shared_preferences/shared_preferences',
      copyright: 'Copyright 2013 The Flutter Authors. All rights reserved.',
      text: r'''Copyright 2013 The Flutter Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.''',
    ),
    LicenseEntry(
      id: 'screen_brightness',
      name: 'screen_brightness',
      version: '2.1.11',
      descKey: 'me.licenseDescScreenBrightness',
      mark: 'B',
      tone: LicenseTone.mint,
      license: 'MIT',
      language: 'Dart',
      source: 'pub.dev',
      homepage: 'https://github.com/aaassseee/screen_brightness',
      copyright: 'Copyright (c) 2021 Jack Liu',
      text: r'''MIT License

Copyright (c) 2021 Jack Liu

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''',
    ),
    LicenseEntry(
      id: 'flutter_i18n',
      name: 'flutter_i18n',
      version: '0.37.1',
      descKey: 'me.licenseDescFlutterI18n',
      mark: 'i',
      tone: LicenseTone.slate,
      license: 'MIT',
      language: 'Dart',
      source: 'pub.dev',
      homepage: 'https://github.com/ilteoood/flutter_i18n',
      copyright: 'Copyright (c) 2018 Matteo Pietro Dazzi',
      text: r'''MIT License

Copyright (c) 2018 Matteo Pietro Dazzi

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''',
    ),
    LicenseEntry(
      id: 'url_launcher',
      name: 'url_launcher',
      version: '6.3.2',
      descKey: 'me.licenseDescUrlLauncher',
      mark: 'U',
      tone: LicenseTone.purple,
      license: 'BSD-3-Clause',
      language: 'Dart',
      source: 'pub.dev',
      homepage:
          'https://github.com/flutter/packages/tree/main/packages/url_launcher/url_launcher',
      copyright: 'Copyright 2013 The Flutter Authors. All rights reserved.',
      text: r'''Copyright 2013 The Flutter Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.''',
    ),
    LicenseEntry(
      id: 'share_plus',
      name: 'share_plus',
      version: '10.1.4',
      descKey: 'me.licenseDescSharePlus',
      mark: 'S',
      tone: LicenseTone.mint,
      license: 'BSD-3-Clause',
      language: 'Dart',
      source: 'pub.dev',
      homepage: 'https://github.com/fluttercommunity/plus_plugins',
      copyright:
          'Copyright 2017, the Flutter project authors. All rights reserved.',
      text:
          r'''Copyright 2017, the Flutter project authors. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google Inc. nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.''',
    ),
    LicenseEntry(
      id: 'package_info_plus',
      name: 'package_info_plus',
      version: '9.0.1',
      descKey: 'me.licenseDescPackageInfoPlus',
      mark: 'P',
      tone: LicenseTone.slate,
      license: 'BSD-3-Clause',
      language: 'Dart',
      source: 'pub.dev',
      homepage: 'https://github.com/fluttercommunity/plus_plugins',
      copyright: 'Copyright 2017 The Chromium Authors. All rights reserved.',
      text: r'''Copyright 2017 The Chromium Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google Inc. nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.''',
    ),
  ];

  static LicenseEntry? byId(String id) {
    for (final e in all) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// 汇总胶囊：按许可证家族计数，顺序固定为 MIT / BSD / GPL / 其他。
  static List<({String family, int count})> get familyCounts {
    const order = ['MIT', 'BSD', 'GPL'];
    final counts = <String, int>{};
    for (final e in all) {
      counts[e.licenseFamily] = (counts[e.licenseFamily] ?? 0) + 1;
    }
    final families = [
      ...order.where(counts.containsKey),
      ...counts.keys.where((k) => !order.contains(k)),
    ];
    return [for (final f in families) (family: f, count: counts[f]!)];
  }
}
