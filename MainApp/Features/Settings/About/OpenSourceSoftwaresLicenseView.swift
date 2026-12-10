//
//  OpenSourceSoftWaresLicenseView.swift
//  MainApp
//
//  Created by ensan on 2020/09/21.
//  Copyright © 2020 ensan. All rights reserved.
//

import Foundation
import KeyboardViews
import SwiftUI

private struct LicenseItem {
    var name: String
    var note: String
    var links: [(String, String)] = []
    var text: String?
}

struct OpenSourceSoftwaresLicenseView: View {
    private let license_mecab = """
    MeCab is copyrighted free software by Taku Kudo <taku@chasen.org> and
    Nippon Telegraph and Telephone Corporation, and is released under
    any of the GPL (see the file GPL), the LGPL (see the file LGPL), or the
    BSD License (see the file BSD).
    """

    private let license_ipadic = """
    Copyright 2000, 2001, 2002, 2003 Nara Institute of Science
    and Technology.  All Rights Reserved.

    Use, reproduction, and distribution of this software is permitted.
    Any copy of this software, whether in its original form or modified,
    must include both the above copyright notice and the following
    paragraphs.

    Nara Institute of Science and Technology (NAIST),
    the copyright holders, disclaims all warranties with regard to this
    software, including all implied warranties of merchantability and
    fitness, in no event shall NAIST be liable for
    any special, indirect or consequential damages or any damages
    whatsoever resulting from loss of use, data or profits, whether in an
    action of contract, negligence or other tortuous action, arising out
    of or in connection with the use or performance of this software.

    A large portion of the dictionary entries
    originate from ICOT Free Software.  The following conditions for ICOT
    Free Software applies to the current dictionary as well.

    Each User may also freely distribute the Program, whether in its
    original form or modified, to any third party or parties, PROVIDED
    that the provisions of Section 3 ("NO WARRANTY") will ALWAYS appear
    on, or be attached to, the Program, which is distributed substantially
    in the same form as set out herein and that such intended
    distribution, if actually made, will neither violate or otherwise
    contravene any of the laws and regulations of the countries having
    jurisdiction over the User or the intended distribution itself.

    NO WARRANTY

    The program was produced on an experimental basis in the course of the
    research and development conducted during the project and is provided
    to users as so produced on an experimental basis.  Accordingly, the
    program is provided without any warranty whatsoever, whether express,
    implied, statutory or otherwise.  The term "warranty" used herein
    includes, but is not limited to, any warranty of the quality,
    performance, merchantability and fitness for a particular purpose of
    the program and the nonexistence of any infringement or violation of
    any right of any third party.

    Each user of the program will agree and understand, and be deemed to
    have agreed and understood, that there is no warranty whatsoever for
    the program and, accordingly, the entire risk arising from or
    otherwise connected with the program is assumed by the user.

    Therefore, neither ICOT, the copyright holder, or any other
    organization that participated in or was otherwise related to the
    development of the program and their respective officials, directors,
    officers and other employees shall be held liable for any and all
    damages, including, without limitation, general, special, incidental
    and consequential damages, arising out of or otherwise in connection
    with the use or inability to use the program or any product, material
    or result produced or otherwise obtained by using the program,
    regardless of whether they have been advised of, or otherwise had
    knowledge of, the possibility of such damages at any time during the
    project or thereafter.  Each user will be deemed to have agreed to the
    foregoing by his or her commencement of use of the program.  The term
    "use" as used herein includes, but is not limited to, the use,
    modification, copying and distribution of the program and the
    production of secondary products from the program.

    In the case where the program, whether in its original form or
    modified, was distributed or delivered to or received by a user from
    any person, organization or entity other than ICOT, unless it makes or
    grants independently of ICOT any specific warranty to the user in
    writing, such person, organization or entity, will also be exempted
    from and not be held liable to the user for any such damages as noted
    above as far as the program is concerned.
    """

    private let license_mit = """
    Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
    """

    private let license_bsd2 = """
    Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

    - Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
    - Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

    THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
    """

    private let license_bsd3 = """
    Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

    - Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
    - Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.
    - Neither the name of the copyright holder nor the names of its contributors may be used to endorse or promote products derived from this software without specific prior written permission.

    THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
    """

    private let license_unicode = """
    UNICODE LICENSE V3

    COPYRIGHT AND PERMISSION NOTICE

    Copyright © 1991-2026 Unicode, Inc.

    NOTICE TO USER: Carefully read the following legal agreement. BY
    DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
    SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
    TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
    DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.

    Permission is hereby granted, free of charge, to any person obtaining a
    copy of data files and any associated documentation (the "Data Files") or
    software and any associated documentation (the "Software") to deal in the
    Data Files or Software without restriction, including without limitation
    the rights to use, copy, modify, merge, publish, distribute, and/or sell
    copies of the Data Files or Software, and to permit persons to whom the
    Data Files or Software are furnished to do so, provided that either (a)
    this copyright and permission notice appear with all copies of the Data
    Files or Software, or (b) this copyright and permission notice appear in
    associated Documentation.

    THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
    KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
    MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
    THIRD PARTY RIGHTS.

    IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
    BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
    OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
    WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
    ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
    FILES OR SOFTWARE.

    Except as contained in this notice, the name of a copyright holder shall
    not be used in advertising or otherwise to promote the sale, use or other
    dealings in these Data Files or Software without prior written
    authorization of the copyright holder.
    """

    private let license_apache2 = """
                                     Apache License
                               Version 2.0, January 2004
                            http://www.apache.org/licenses/

       TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

       1. Definitions.

          "License" shall mean the terms and conditions for use, reproduction,
          and distribution as defined by Sections 1 through 9 of this document.

          "Licensor" shall mean the copyright owner or entity authorized by
          the copyright owner that is granting the License.

          "Legal Entity" shall mean the union of the acting entity and all
          other entities that control, are controlled by, or are under common
          control with that entity. For the purposes of this definition,
          "control" means (i) the power, direct or indirect, to cause the
          direction or management of such entity, whether by contract or
          otherwise, or (ii) ownership of fifty percent (50%) or more of the
          outstanding shares, or (iii) beneficial ownership of such entity.

          "You" (or "Your") shall mean an individual or Legal Entity
          exercising permissions granted by this License.

          "Source" form shall mean the preferred form for making modifications,
          including but not limited to software source code, documentation
          source, and configuration files.

          "Object" form shall mean any form resulting from mechanical
          transformation or translation of a Source form, including but
          not limited to compiled object code, generated documentation,
          and conversions to other media types.

          "Work" shall mean the work of authorship, whether in Source or
          Object form, made available under the License, as indicated by a
          copyright notice that is included in or attached to the work
          (an example is provided in the Appendix below).

          "Derivative Works" shall mean any work, whether in Source or Object
          form, that is based on (or derived from) the Work and for which the
          editorial revisions, annotations, elaborations, or other modifications
          represent, as a whole, an original work of authorship. For the purposes
          of this License, Derivative Works shall not include works that remain
          separable from, or merely link (or bind by name) to the interfaces of,
          the Work and Derivative Works thereof.

          "Contribution" shall mean any work of authorship, including
          the original version of the Work and any modifications or additions
          to that Work or Derivative Works thereof, that is intentionally
          submitted to Licensor for inclusion in the Work by the copyright owner
          or by an individual or Legal Entity authorized to submit on behalf of
          the copyright owner. For the purposes of this definition, "submitted"
          means any form of electronic, verbal, or written communication sent
          to the Licensor or its representatives, including but not limited to
          communication on electronic mailing lists, source code control systems,
          and issue tracking systems that are managed by, or on behalf of, the
          Licensor for the purpose of discussing and improving the Work, but
          excluding communication that is conspicuously marked or otherwise
          designated in writing by the copyright owner as "Not a Contribution."

          "Contributor" shall mean Licensor and any individual or Legal Entity
          on behalf of whom a Contribution has been received by Licensor and
          subsequently incorporated within the Work.

       2. Grant of Copyright License. Subject to the terms and conditions of
          this License, each Contributor hereby grants to You a perpetual,
          worldwide, non-exclusive, no-charge, royalty-free, irrevocable
          copyright license to reproduce, prepare Derivative Works of,
          publicly display, publicly perform, sublicense, and distribute the
          Work and such Derivative Works in Source or Object form.

       3. Grant of Patent License. Subject to the terms and conditions of
          this License, each Contributor hereby grants to You a perpetual,
          worldwide, non-exclusive, no-charge, royalty-free, irrevocable
          (except as stated in this section) patent license to make, have made,
          use, offer to sell, sell, import, and otherwise transfer the Work,
          where such license applies only to those patent claims licensable
          by such Contributor that are necessarily infringed by their
          Contribution(s) alone or by combination of their Contribution(s)
          with the Work to which such Contribution(s) was submitted. If You
          institute patent litigation against any entity (including a
          cross-claim or counterclaim in a lawsuit) alleging that the Work
          or a Contribution incorporated within the Work constitutes direct
          or contributory patent infringement, then any patent licenses
          granted to You under this License for that Work shall terminate
          as of the date such litigation is filed.

       4. Redistribution. You may reproduce and distribute copies of the
          Work or Derivative Works thereof in any medium, with or without
          modifications, and in Source or Object form, provided that You
          meet the following conditions:

          (a) You must give any other recipients of the Work or
              Derivative Works a copy of this License; and

          (b) You must cause any modified files to carry prominent notices
              stating that You changed the files; and

          (c) You must retain, in the Source form of any Derivative Works
              that You distribute, all copyright, patent, trademark, and
              attribution notices from the Source form of the Work,
              excluding those notices that do not pertain to any part of
              the Derivative Works; and

          (d) If the Work includes a "NOTICE" text file as part of its
              distribution, then any Derivative Works that You distribute must
              include a readable copy of the attribution notices contained
              within such NOTICE file, excluding those notices that do not
              pertain to any part of the Derivative Works, in at least one
              of the following places: within a NOTICE text file distributed
              as part of the Derivative Works; within the Source form or
              documentation, if provided along with the Derivative Works; or,
              within a display generated by the Derivative Works, if and
              wherever such third-party notices normally appear. The contents
              of the NOTICE file are for informational purposes only and
              do not modify the License. You may add Your own attribution
              notices within Derivative Works that You distribute, alongside
              or as an addendum to the NOTICE text from the Work, provided
              that such additional attribution notices cannot be construed
              as modifying the License.

          You may add Your own copyright statement to Your modifications and
          may provide additional or different license terms and conditions
          for use, reproduction, or distribution of Your modifications, or
          for any such Derivative Works as a whole, provided Your use,
          reproduction, and distribution of the Work otherwise complies with
          the conditions stated in this License.

       5. Submission of Contributions. Unless You explicitly state otherwise,
          any Contribution intentionally submitted for inclusion in the Work
          by You to the Licensor shall be under the terms and conditions of
          this License, without any additional terms or conditions.
          Notwithstanding the above, nothing herein shall supersede or modify
          the terms of any separate license agreement you may have executed
          with Licensor regarding such Contributions.

       6. Trademarks. This License does not grant permission to use the trade
          names, trademarks, service marks, or product names of the Licensor,
          except as required for reasonable and customary use in describing the
          origin of the Work and reproducing the content of the NOTICE file.

       7. Disclaimer of Warranty. Unless required by applicable law or
          agreed to in writing, Licensor provides the Work (and each
          Contributor provides its Contributions) on an "AS IS" BASIS,
          WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
          implied, including, without limitation, any warranties or conditions
          of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A
          PARTICULAR PURPOSE. You are solely responsible for determining the
          appropriateness of using or redistributing the Work and assume any
          risks associated with Your exercise of permissions under this License.

       8. Limitation of Liability. In no event and under no legal theory,
          whether in tort (including negligence), contract, or otherwise,
          unless required by applicable law (such as deliberate and grossly
          negligent acts) or agreed to in writing, shall any Contributor be
          liable to You for damages, including any direct, indirect, special,
          incidental, or consequential damages of any character arising as a
          result of this License or out of the use or inability to use the
          Work (including but not limited to damages for loss of goodwill,
          work stoppage, computer failure or malfunction, or any and all
          other commercial damages or losses), even if such Contributor
          has been advised of the possibility of such damages.

       9. Accepting Warranty or Additional Liability. While redistributing
          the Work or Derivative Works thereof, You may choose to offer,
          and charge a fee for, acceptance of support, warranty, indemnity,
          or other liability obligations and/or rights consistent with this
          License. However, in accepting such obligations, You may act only
          on Your own behalf and on Your sole responsibility, not on behalf
          of any other Contributor, and only if You agree to indemnify,
          defend, and hold each Contributor harmless for any liability
          incurred by, or claims asserted against, such Contributor by reason
          of your accepting any such warranty or additional liability.



    END OF TERMS AND CONDITIONS
    """

    // KoeStyle: アプリに同梱（Qwen3 は追加ダウンロード）しているもの。依存を足したら、ここにも足す
    private var bundled: [LicenseItem] {[
        .init(name: "Unicode / CLDR", note: "絵文字の辞書データは Unicode の絵文字データと CLDR から作られています。", text: license_unicode),
        .init(name: "AzooKeyKanaKanjiConverter", note: "かな漢字変換エンジンとして使用しています。", links: [
            ("AzooKeyKanaKanjiConverter", "https://github.com/azooKey/AzooKeyKanaKanjiConverter/blob/main/LICENSE"),
        ], text: "MIT License\n\nCopyright (c) 2023 Miwa / Ensan\n\n\(license_mit)"),
        .init(name: "azooKey_dictionary_storage", note: "変換の辞書データとして使用しています。Copyright 2024 Miwa / ensan（Apache License 2.0）", links: [
            ("azooKey_dictionary_storage", "https://github.com/ensan-hcl/azooKey_dictionary_storage/blob/main/LICENSE"),
        ]),
        .init(name: "zenz-v3.2", note: "ニューラルかな漢字変換のモデル zenz-v3.2-small / xsmall（Miwa-Keita 作、CC BY-SA 4.0、改変なし）を同梱しています。", links: [
            ("zenz-v3.2-small-gguf", "https://huggingface.co/Miwa-Keita/zenz-v3.2-small-gguf"),
            ("zenz-v3.2-xsmall-gguf", "https://huggingface.co/Miwa-Keita/zenz-v3.2-xsmall-gguf"),
            ("CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/legalcode"),
        ]),
        .init(name: "Qwen3", note: "追加でダウンロードする整形・要約のモデルです（mlx-community による MLX 形式の 4 ビット版）。Copyright 2024 Alibaba Cloud（Apache License 2.0）", links: [
            ("Qwen3 License", "https://huggingface.co/Qwen/Qwen3-1.7B/blob/main/LICENSE"),
            ("mlx-community/Qwen3-1.7B-4bit", "https://huggingface.co/mlx-community/Qwen3-1.7B-4bit"),
            ("mlx-community/Qwen3-4B-4bit", "https://huggingface.co/mlx-community/Qwen3-4B-4bit"),
        ]),
        .init(name: "llama.cpp", note: "zenz を動かすために使用しています。", links: [
            ("llama.cpp", "https://github.com/ggml-org/llama.cpp/blob/master/LICENSE"),
        ], text: "MIT License\n\nCopyright (c) 2023-2024 The ggml authors\n\n\(license_mit)"),
        .init(name: "MLX", note: "Qwen3 を動かすために MLX・MLX C・MLX Swift・MLX Swift LM を使用しています。", links: [
            ("mlx", "https://github.com/ml-explore/mlx/blob/main/LICENSE"),
            ("mlx-c", "https://github.com/ml-explore/mlx-c/blob/main/LICENSE"),
            ("mlx-swift", "https://github.com/ml-explore/mlx-swift/blob/main/LICENSE"),
            ("mlx-swift-lm", "https://github.com/ml-explore/mlx-swift-lm/blob/main/LICENSE"),
        ], text: "MIT License\n\nCopyright © 2023 Apple Inc.\nCopyright (c) 2023 ml-explore\nCopyright (c) 2024 ml-explore\n\n\(license_mit)"),
        .init(name: "PocketFFT", note: "MLX に含まれています。", text: "Copyright (C) 2010-2018 Max-Planck-Society\nAll rights reserved.\n\n\(license_bsd3)"),
        .init(name: "JSON for Modern C++", note: "MLX に含まれています。", links: [
            ("nlohmann/json", "https://github.com/nlohmann/json"),
        ], text: "MIT License\n\nCopyright (c) 2013-2026 Niels Lohmann\n\n\(license_mit)"),
        .init(name: "metal-cpp", note: "MLX に含まれています。Copyright Apple Inc.（Apache License 2.0）", links: [
            ("metal-cpp", "https://developer.apple.com/metal/cpp/"),
        ]),
        .init(name: "Swift Transformers", note: "文章の分割（tokenizer）に使用しています。Copyright 2022 Hugging Face SAS.（Apache License 2.0）", links: [
            ("swift-tokenizers", "https://github.com/ensan-hcl/swift-tokenizers/blob/main/LICENSE"),
        ]),
        .init(name: "Jinja", note: "Swift Transformers が使用しています。", links: [
            ("Jinja", "https://github.com/johnmai-dev/Jinja"),
        ], text: "MIT License\n\nCopyright (c) 2024 John Mai\n\n\(license_mit)"),
        .init(name: "Swift Numerics", note: "MLX Swift が使用しています（Apache License 2.0）。", links: [
            ("Swift Numerics", "https://github.com/apple/swift-numerics/blob/main/LICENSE.txt"),
        ]),
        .init(name: "SwiftyMarisa / marisa-trie", note: "言語モデルの検索に使用しています（BSD 2-Clause License を選択）。", links: [
            ("SwiftyMarisa", "https://github.com/ensan-hcl/SwiftyMarisa"),
            ("marisa-trie", "https://github.com/s-yata/marisa-trie"),
        ], text: "Copyright (c) 2016, Vladimir Solomenchuk\nCopyright (c) 2010-2025, Susumu Yata\nAll rights reserved.\n\n\(license_bsd2)"),
        .init(name: "Google Mobile Ads SDK", note: "ストア版の広告の表示に使用しています（Google User Messaging Platform を含む）。Copyright Google LLC。利用条件は Google の規約に従います。", links: [
            ("Google AdMob Terms", "https://developers.google.com/admob/terms"),
            ("swift-package-manager-google-mobile-ads", "https://github.com/googleads/swift-package-manager-google-mobile-ads"),
        ]),
    ]}

    var body: some View {
        Form {
            Section {
                Text("本アプリケーションは多くのオープンソースソフトウェアを用いて作成されています。この場を借りて感謝申し上げます。")
            }
            Group {
                Section {
                    Text(verbatim: "SudachiDict").font(.title).padding()
                    Text("本アプリケーションは基礎的な語彙の基盤としてSudachiDictを使用しています。")

                    FallbackLink("License", destination: "https://github.com/WorksApplications/SudachiDict/blob/develop/LICENSE-2.0.txt")
                    FallbackLink(verbatim: "SudachiDict", destination: "https://github.com/WorksApplications/SudachiDict")
                }
                Section {
                    Text(verbatim: "IPAdic").font(.title).padding()
                    Text("本アプリケーションは基礎的な語彙の基盤としてIPAdicを使用しています。")
                    Text(license_ipadic)
                }
                Section {
                    Text(verbatim: "MeCab").font(.title).padding()
                    Text("本アプリケーションは形態素解析器としてMeCabを使用しています。")
                    FallbackLink(verbatim: "MeCab: Yet Another Part-of-Speech and Morphological Analyzer", destination: "https://taku910.github.io/mecab/")
                    Text(license_mecab)
                }
                Section {
                    Text(verbatim: "mecab-ipadic-NEologd").font(.title).padding()
                    Text("本アプリケーションは固有名詞などの解析のためmecab-ipadic-NEologdを使用しています。")
                    FallbackLink("License", destination: "https://github.com/neologd/mecab-ipadic-neologd/blob/master/COPYING")
                    FallbackLink(verbatim: "mecab-ipadic-NEologd : Neologism dictionary for MeCab", destination: "https://github.com/neologd/mecab-ipadic-neologd")
                }
                Section {
                    Text(verbatim: "Mozc").font(.title).padding()
                    Text("本アプリケーションはMozcの一部のデータを利用しています。")
                    FallbackLink(verbatim: "BSD 3-Clause \"New\" or \"Revised\" License", destination: "https://github.com/google/mozc/blob/master/LICENSE")
                    FallbackLink(verbatim: "Mozc", destination: "https://github.com/google/mozc")
                    Text(verbatim: "Copyright 2010-2022, Google Inc.")
                }
                Section {
                    Text(verbatim: "japanese-word2vec-model-builder").font(.title).padding()
                    Text("本アプリケーションは変換精度の向上のためjapanese-word2vec-model-builderを使用しています。")
                    FallbackLink("License", destination: "https://github.com/shiroyagicorp/japanese-word2vec-model-builder/blob/master/LICENSE")
                    FallbackLink(verbatim: "Japanese Word2Vec Model Builder", destination: "https://github.com/shiroyagicorp/japanese-word2vec-model-builder")
                }

                Group {
                    Section {
                        Text(verbatim: "Emoji-IME-Dictionary").font(.title).padding()
                        Text("本アプリケーションは絵文字への変換候補を表示するためにEmoji-IME-Dictionaryのデータを使用しています。")
                        FallbackLink("License", destination: "https://github.com/peaceiris/emoji-ime-dictionary/blob/main/LICENSE")
                        FallbackLink(verbatim: "Emoji-IME-Dictionary", destination: "https://github.com/peaceiris/emoji-ime-dictionary")
                    }

                    Section {
                        Text(verbatim: "Kaomojitoka to Google IME Dictionary").font(.title).padding()
                        Text("本アプリケーションは顔文字への変換候補を表示するためにKaomojitoka to Google IME Dictionaryのデータを使用しています。")
                        FallbackLink("License", destination: "https://github.com/nikukyugamer/kaomojitoka-to-google-ime-dictionary/blob/master/LICENSE")
                        FallbackLink(
                            verbatim: "Kaomojitoka to Google IME Dictionary",
                            destination: "https://github.com/nikukyugamer/kaomojitoka-to-google-ime-dictionary"
                        )
                    }

                    Section {
                        Text(verbatim: "Kaomojic").font(.title).padding()
                        Text("本アプリケーションは顔文字への変換候補を表示するためにKaomojicのデータを使用しています。")
                        FallbackLink("License", destination: "https://github.com/mika-f/kaomojic/blob/develop/LICENSE")
                        FallbackLink(verbatim: "Kaomojic", destination: "https://github.com/mika-f/kaomojic")
                    }
                }

                Section {
                    Text(verbatim: "CustardKit").font(.title).padding()
                    Text("本アプリケーションで利用可能なカスタムタブのデータ構造の記述をCustardKitとしてオープンソースで公開し、アプリ内でも使用しています。")
                    FallbackLink("License", destination: "https://github.com/azooKey/CustardKit/blob/main/LICENSE")
                    FallbackLink(
                        verbatim: "CustardKit",
                        destination: "https://github.com/azooKey/CustardKit"
                    )
                }
                Group {
                    Section {
                        Text(verbatim: "Swift Algorithms").font(.title).padding()
                        Text("本アプリケーションはSwift Algorithmsを使用しています。")
                        FallbackLink(verbatim: "Apache License 2.0", destination: "https://github.com/apple/swift-algorithms/blob/main/LICENSE.txt")
                        FallbackLink(
                            verbatim: "Swift Algorithms",
                            destination: "https://github.com/apple/swift-algorithms"
                        )
                    }
                    Section {
                        Text(verbatim: "Swift Collections").font(.title).padding()
                        Text("本アプリケーションはSwift Collectionsを使用しています。")
                        FallbackLink(verbatim: "Apache License 2.0", destination: "https://github.com/apple/swift-collections/blob/main/LICENSE.txt")
                        FallbackLink(
                            verbatim: "Swift Collections",
                            destination: "https://github.com/apple/swift-collections"
                        )
                    }
                }
            }
            ForEach(bundled, id: \.name) { item in
                Section {
                    Text(verbatim: item.name).font(.title).padding()
                    Text(verbatim: item.note)
                    ForEach(item.links, id: \.1) { link in
                        FallbackLink(verbatim: link.0, destination: link.1)
                    }
                    if let text = item.text {
                        Text(verbatim: text)
                    }
                }
            }
            Section {
                Text(verbatim: "Apache License 2.0").font(.title).padding()
                ForEach(Array(license_apache2.components(separatedBy: "\n\n").enumerated()), id: \.offset) { paragraph in
                    Text(verbatim: paragraph.element)
                }
            }
            #if !KOE_STORE  // KoeStyle: ストア版は azooKey のロゴとお礼を出さない（声の設定シートからこの画面に来られるため）
            Section {
                HStack {
                    FunnyAzooKeyIcon()
                    Spacer()
                    Text("azooKeyを使ってくれてありがとう！")
                }
            }
            #endif
        }
        .multilineTextAlignment(.leading)
        .navigationBarTitle(Text("オープンソースソフトウェア"), displayMode: .inline)
    }
}

private struct FunnyAzooKeyIcon: View {
    init(stage: Stage = .normal) {
        self._stage = .init(initialValue: stage)
    }

    struct NormalAnimationValue {
        // degrees
        var angle: Double = -10
    }
    struct KingAnimationValue {
        // degrees
        var yAngle: Double = -10
        var scale: Double = 1.0
    }
    struct FireAnimationValue {
        // degrees
        var yAngle: Double = 0
        var scale: Double = 1.0
    }
    enum Stage {
        case normal
        case king
        case fire
    }
    @Namespace private var namespace
    @State private var stage: Stage = .normal

    private var iconCore: some View {
        AzooKeyIcon(fontSize: 60)
            .matchedGeometryEffect(id: "icon", in: namespace)
    }

    var body: some View {
        if #available(iOS 17, *) {
            switch stage {
            case .normal:
                iconCore
                    .keyframeAnimator(initialValue: NormalAnimationValue()) { content, value in
                        content
                            .rotationEffect(Angle(degrees: value.angle))
                    } keyframes: { _ in
                        KeyframeTrack(\.angle) {
                            CubicKeyframe(10, duration: 0.5)
                            CubicKeyframe(-10, duration: 0.5)
                        }
                    }
                    .onTapGesture {
                        withAnimation {
                            self.stage = Bool.random() ? .king : .fire
                        }
                    }
            case .king:
                AzooKeyIcon(fontSize: 60, looks: .king)
                    .matchedGeometryEffect(id: "icon", in: namespace)
                    .keyframeAnimator(initialValue: KingAnimationValue()) { content, value in
                        content
                            .rotationEffect(Angle(degrees: value.yAngle))
                            .scaleEffect(value.scale)
                    } keyframes: { _ in
                        KeyframeTrack(\.yAngle) {
                            CubicKeyframe(10, duration: 0.5)
                            CubicKeyframe(-10, duration: 0.5)
                        }
                        KeyframeTrack(\.scale) {
                            SpringKeyframe(1, duration: 0.2)
                            SpringKeyframe(1.4, duration: 0.6)
                            SpringKeyframe(1, duration: 0.2)
                        }
                    }
                    .onTapGesture {
                        withAnimation {
                            self.stage = .normal
                        }
                    }
            case .fire:
                AzooKeyIcon(fontSize: 60, looks: .fire)
                    .matchedGeometryEffect(id: "icon", in: namespace)
                    .keyframeAnimator(initialValue: FireAnimationValue()) { content, value in
                        content
                            .rotationEffect(Angle(degrees: value.yAngle))
                            .scaleEffect(value.scale)
                    } keyframes: { _ in
                        KeyframeTrack(\.yAngle) {
                            SpringKeyframe(20, duration: 0.8)
                            CubicKeyframe(0, duration: 0.2)
                        }
                    }
                    .onTapGesture {
                        withAnimation {
                            self.stage = .normal
                        }
                    }
            }
        } else {
            iconCore
        }
    }
}

#Preview {
    VStack {
        FunnyAzooKeyIcon(stage: .normal)
        FunnyAzooKeyIcon(stage: .king)
        FunnyAzooKeyIcon(stage: .fire)
    }
}
