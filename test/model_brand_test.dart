import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/core/ai/brand_logos.dart';
import 'package:towork/core/ai/model_identity.dart';
import 'package:towork/domain/ai/model_gateway.dart';

void main() {
  test(
    'model identity distinguishes providers and unknown compatible routes',
    () {
      expect(brandOfModel('Kimi-K3'), AiBrand.kimi);
      expect(brandOfModel('DeepSeek-chat'), AiBrand.deepseek);
      expect(brandOfModel('GLM-5.3'), AiBrand.zhipu);
      expect(brandOfModel('claude-sonnet-4-5'), AiBrand.claude);
      expect(brandOfModel('gemini-2.5-pro'), AiBrand.gemini);
      expect(brandOfModel('gpt-4.1'), AiBrand.openai);
      expect(brandOfModel('o3-mini'), AiBrand.openai);
      expect(brandOfModel('private-route'), AiBrand.compatible);
      expect(brandOfModel('  org/team/DeepSeek-chat '), AiBrand.deepseek);
      expect(brandOfModel('Qwen/QwQ-32B'), AiBrand.qwen);
      expect(brandOfModel('meta-llama/Llama-3.2'), AiBrand.meta);
      expect(brandOfModel('minimax/MiniMax-M2'), AiBrand.minimax);
      expect(brandOfModel('MistralAI/Mixtral-8x7B'), AiBrand.mistral);
      expect(brandOfModel('Grok-4'), AiBrand.grok);
      expect(brandOfModel('Gemma3:9b'), AiBrand.gemma);
      expect(brandOfModel('doubao-seed'), AiBrand.doubao);
      expect(brandOfModel('ollama'), AiBrand.ollama);
      expect(brandOfModel('hunyuan-t1'), AiBrand.hunyuan);
      expect(brandOfModel('step-3.5-flash'), AiBrand.stepfun);
      expect(brandOfModel('openai/private-route'), AiBrand.compatible);
      expect(brandOfProduct(ProviderKind.custom), AiBrand.compatible);
    },
  );

  test('every built-in model is recognized when routed through a gateway', () {
    for (final product in ProviderCatalog.all) {
      for (final preset in product.models) {
        expect(
          brandOfModel('office/${preset.id}'),
          brandOfProduct(product.kind),
          reason: preset.id,
        );
      }
    }
  });

  test(
    'matches the model family through route, version and registry prefixes',
    () {
      const cases = {
        'us.anthropic.claude-3-5-sonnet-20241022-v2:0': AiBrand.claude,
        'global.anthropic.claude-sonnet-4-5-v1:0': AiBrand.claude,
        'eu.meta.llama3-2-90b-instruct-v1:0': AiBrand.meta,
        'deepseek.deepseek-r1-v1:0': AiBrand.deepseek,
        'mistral.mixtral-8x7b-instruct-v0:1': AiBrand.mistral,
        'openai:gpt-4.1': AiBrand.openai,
        'openai/ft:gpt-4o-mini:project:example:123': AiBrand.openai,
        'gemini:latest': AiBrand.gemini,
        'ollama:latest': AiBrand.ollama,
        'ollama:llama3.1:8b': AiBrand.meta,
        'deepseek.v3.2': AiBrand.deepseek,
        'google:gemini-2.5-pro': AiBrand.gemini,
        'models/claude-3-5-sonnet@20241022': AiBrand.claude,
        'workspace/ChatGLM4-9B': AiBrand.zhipu,
        'Qwen/Qwen3.5-9B': AiBrand.qwen,
        'router/Meta-Llama-3.1-70B': AiBrand.meta,
        'models/deepseek_r1:7b': AiBrand.deepseek,
        'team/o3:latest': AiBrand.openai,
        'o4': AiBrand.openai,
        'gpt-oss-20b:latest': AiBrand.openai,
        'k3.1-pro': AiBrand.kimi,
      };
      for (final entry in cases.entries) {
        expect(brandOfModel(entry.key), entry.value, reason: entry.key);
      }
    },
  );

  test('private aliases and namespace names alone never imply a family', () {
    for (final value in [
      '',
      ' ',
      'team/',
      'models/llamaindex',
      'geminix',
      'claudette',
      'glmer',
      'private/gptbuilder',
      'qwensemble',
      'kimiko',
      'grokking',
      'minimaxer',
      'moonshotter',
      'my-gpt-4o',
      'o365',
      'k3s',
      'step-counter',
      'anthropic:private-route',
      'us.anthropic.my-deployment',
      'openai/secret',
      'group/private:claude',
      'https://relay.test/gpt-4o',
    ]) {
      expect(brandOfModel(value), AiBrand.compatible, reason: value);
    }
  });

  test(
    'matching leaves complete, case-sensitive override keys independent',
    () {
      const model = 'Team/OpenAI:GPT-4.1';
      const icons = {model: 'compatible', 'gpt-4.1': 'deepseek'};
      expect(modelBrand(ProviderKind.custom, model, icons), AiBrand.compatible);
      expect(
        modelBrand(ProviderKind.custom, model.toLowerCase(), icons),
        AiBrand.openai,
      );
      expect(
        modelBrand(ProviderKind.custom, 'gpt-4.1', icons),
        AiBrand.deepseek,
      );
    },
  );

  test(
    'manual choices match full IDs and cannot override built-in accounts',
    () {
      const icons = {'team/GPT-4.1': 'compatible', 'gpt-4.1': 'retired'};
      expect(
        modelBrand(ProviderKind.custom, 'team/GPT-4.1', icons),
        AiBrand.compatible,
      );
      expect(
        modelBrand(ProviderKind.custom, 'team/gpt-4.1', icons),
        AiBrand.openai,
      );
      expect(
        modelBrand(ProviderKind.custom, 'org/GPT-4.1', icons),
        AiBrand.openai,
      );
      expect(modelBrand(ProviderKind.custom, 'gpt-4.1', icons), AiBrand.openai);
      expect(
        modelBrand(ProviderKind.deepseek, 'team/GPT-4.1', icons),
        AiBrand.deepseek,
      );
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets('brand assets decode at small and badge sizes in $brightness', (
      tester,
    ) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: RepaintBoundary(
              key: key,
              child: Wrap(
                children: [
                  for (final brand in AiBrand.values)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BrandLogo(brand: brand, size: 14),
                        BrandLogo(brand: brand, size: 36, badge: true),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BrandLogo), findsNWidgets(AiBrand.values.length * 2));
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes;
      }))!;
      for (var i = 0; i < bytes.lengthInBytes; i += 4) {
        expect(
          bytes.getUint8(i),
          bytes.getUint8(i + 1),
          reason: 'brand pixels are monochrome',
        );
        expect(bytes.getUint8(i + 1), bytes.getUint8(i + 2));
      }
      expect(tester.takeException(), isNull);
    });
  }
}
