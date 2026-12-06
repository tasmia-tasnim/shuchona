import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shuchona/core/constants/app_constants.dart';
import 'package:shuchona/core/localization/app_strings.dart';
import 'package:shuchona/core/offline_sync/app_state_providers.dart';
import 'package:shuchona/core/theme/app_colors.dart';
import 'package:shuchona/core/tts_stt/voice_service.dart';
import 'package:shuchona/core/tts_stt/voice_waveform_widget.dart';
import 'package:shuchona/core/widgets/accessible_card.dart';
import 'package:shuchona/core/widgets/mandatory_disclaimer_banner.dart';
import 'package:shuchona/core/widgets/severity_badge.dart';
import 'package:shuchona/core/widgets/shuchona_app_bar.dart';
import 'package:shuchona/core/widgets/shuchona_logo.dart';
import 'package:shuchona/features/find_care/find_care_provider.dart';
import 'package:shuchona/features/voice_chatbot/chatbot_provider.dart';

/// Modules 2, 3 & 4: Multilingual Safety-Aligned AI Chatbot (Voice STT + TTS).
/// - Push-to-Talk Bangla/English STT with animated waveform indicator
/// - Structured assistant cards with prominent `🔊 Read Aloud` button
/// - Tier 1 Deterministic Red-Flag interception BEFORE any LLM call
class VoiceChatbotScreen extends ConsumerStatefulWidget {
  const VoiceChatbotScreen({super.key, this.initialMoodScore});

  final int? initialMoodScore;

  @override
  ConsumerState<VoiceChatbotScreen> createState() => _VoiceChatbotScreenState();
}

class _VoiceChatbotScreenState extends ConsumerState<VoiceChatbotScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  bool _voiceAloudEnabled = false;
  bool _moodSessionStarted = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialMoodScore != null && !_moodSessionStarted) {
      _moodSessionStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref
            .read(chatbotProvider.notifier)
            .startMoodSupportSession(moodScore: widget.initialMoodScore!);
        _scrollToBottom();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _toggleVoiceAloud() async {
    final next = !_voiceAloudEnabled;
    setState(() => _voiceAloudEnabled = next);

    final voiceNotifier = ref.read(voiceControllerProvider.notifier);
    if (!next) {
      await voiceNotifier.stopSpeaking();
      return;
    }

    // When turning Voice Aloud ON, immediately read the latest assistant reply aloud
    final locale = ref.read(localeProvider);
    final messages = ref.read(chatbotProvider).messages;
    final latestAssistant = messages.lastWhere(
      (m) => !m.isUser,
      orElse: () => messages.last,
    );
    if (!latestAssistant.isUser) {
      await voiceNotifier.speak(
        latestAssistant.localizedText(locale),
        locale: locale,
        tag: 'chat_aloud_${latestAssistant.id}',
      );
    }
  }

  Future<void> _submitText(String text) async {
    if (text.trim().isEmpty || ref.read(chatbotProvider).isThinking) return;
    _controller.clear();
    _scrollToBottom();
    final reply = await ref.read(chatbotProvider.notifier).sendMessage(text);
    _scrollToBottom();

    // Auto-speak urgent red-flag alert OR any AI reply when Voice Aloud is ON!
    final locale = ref.read(localeProvider);
    if (reply.redFlagMatch != null) {
      await ref
          .read(voiceControllerProvider.notifier)
          .speak(
            locale.isBangla
                ? reply.redFlagMatch!.spokenAlertBn
                : reply.redFlagMatch!.spokenAlertEn,
            locale: locale,
            tag: reply.id,
          );
    } else if (_voiceAloudEnabled) {
      await ref
          .read(voiceControllerProvider.notifier)
          .speak(
            reply.localizedText(locale),
            locale: locale,
            tag: 'chat_aloud_${reply.id}',
          );
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent + 180,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _toggleVoiceListening() async {
    final voice = ref.read(voiceControllerProvider);
    final notifier = ref.read(voiceControllerProvider.notifier);
    final locale = ref.read(localeProvider);

    if (voice.isListening) {
      await notifier.stopListening();
      if (_controller.text.trim().isNotEmpty) {
        await _submitText(_controller.text);
      }
      return;
    }

    await notifier.startListening(
      locale: locale,
      onResult: (words, isFinal) {
        _controller.text = words;
        if (isFinal && words.trim().isNotEmpty) {
          _submitText(words);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final isDark = ref.watch(highContrastDarkProvider);
    final chat = ref.watch(chatbotProvider);
    final voice = ref.watch(voiceControllerProvider);
    final s = AppStrings(locale);
    final primary = isDark ? AppColors.darkAccentBlue : AppColors.primaryTeal;

    final quickPrompts = s.isBn
        ? [
            'আমার অনেক চুল পড়ছে কয়েক সপ্তাহ ধরে',
            'আজ মনটা খুব অস্থির ও মানসিক চাপ লাগছে',
            'সূচনা নামটি কোথা থেকে এসেছে?',
            'আমার ২ মাস ধরে মাসিক অনিয়মিত',
          ]
        : [
            'I have been losing a lot of hair lately',
            'I am feeling really stressed and overwhelmed',
            'Where did the name SHUCHONA come from?',
            'My periods have been irregular for 2 months',
          ];

    final gutter = ((MediaQuery.sizeOf(context).width - 840) / 2).clamp(
      14.0,
      double.infinity,
    );

    return Scaffold(
      appBar: ShuchonaAppBar(
        title: s.tr('সূচনার সাথে চ্যাট', 'Chat with SHUCHONA'),
        showBackButton: true,
        extraActions: [
          if (chat.messages.length > 1)
            IconButton(
              tooltip: s.tr('নতুন চ্যাট', 'New chat'),
              onPressed: () {
                ref.read(voiceControllerProvider.notifier).stopSpeaking();
                ref.read(chatbotProvider.notifier).clearConversation();
              },
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: Column(
        children: [
          // Top Voice Aloud Toggle Bar + Quick Starter Prompts
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkCard : AppColors.lightCard,
              border: Border(
                bottom: BorderSide(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _voiceAloudEnabled
                              ? (isDark
                                    ? AppColors.darkEmeraldBg
                                    : AppColors.secondaryEmeraldDark)
                              : (isDark
                                    ? AppColors.darkCardElevated
                                    : AppColors.lightCanvas),
                          foregroundColor: _voiceAloudEnabled
                              ? Colors.white
                              : Theme.of(context).colorScheme.onSurface,
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _toggleVoiceAloud,
                        icon: Icon(
                          _voiceAloudEnabled
                              ? (voice.isSpeaking
                                    ? Icons.graphic_eq_rounded
                                    : Icons.volume_up_rounded)
                              : Icons.volume_off_rounded,
                        ),
                        label: Text(
                          _voiceAloudEnabled
                              ? (voice.isSpeaking
                                    ? s.tr(
                                        'ভয়েস চালু (শোনাচ্ছে — থামাতে চাপুন)',
                                        'Voice Aloud ON (Speaking — Tap to Stop)',
                                      )
                                    : s.tr(
                                        'ভয়েস চালু আছে (বন্ধ করতে চাপুন)',
                                        'Voice Aloud ON (Tap to Stop)',
                                      ))
                              : s.tr(
                                  'ভয়েস চালু করুন (বাংলা ও ইংরেজি)',
                                  'Turn On Voice Aloud (Bangla & English)',
                                ),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: quickPrompts
                        .map(
                          (prompt) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              avatar: Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 16,
                                color: primary,
                              ),
                              label: Text(prompt),
                              onPressed: () => _submitText(prompt),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
            ),
          ),

          // Chat Stream (centered column on wide Web monitors)
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 18),
              itemCount:
                  chat.messages.length +
                  (chat.isThinking ? 1 : 0) +
                  (!chat.isThinking && chat.showMoodRecheckCard ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= chat.messages.length) {
                  if (chat.isThinking) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: AccessibleCard(
                        child: Row(
                          children: [
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2.5),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                s.tr(
                                  'সূচনা উত্তর প্রস্তুত করছে...',
                                  'SHUCHONA is preparing safe guidance...',
                                ),
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  // Post-Comfort Interactive Mood Re-Check Card
                  final moodOptions = [
                    (score: 1, emoji: '😞', bn: 'খুব খারাপ', en: 'Very Low'),
                    (score: 2, emoji: '😟', bn: 'খারাপ', en: 'Low'),
                    (score: 3, emoji: '😐', bn: 'মোটামুটি', en: 'Okay'),
                    (score: 4, emoji: '🙂', bn: 'ভালো', en: 'Good'),
                    (score: 5, emoji: '😊', bn: 'খুব ভালো', en: 'Great'),
                  ];
                  return Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 12),
                    child: AccessibleCard(
                      backgroundColor: isDark
                          ? AppColors.darkTealBg
                          : AppColors.primaryTealLight,
                      borderColor: primary.withValues(alpha: 0.45),
                      borderWidth: 1.5,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.favorite_rounded, color: primary, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  s.tr(
                                    'কথা বলার পর এখন আপনার মন কেমন লাগছে?',
                                    'How is your mood feeling now?',
                                  ),
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w900),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            s.tr(
                              'আপনার মুড কি একটু ভালো হয়েছে? নিচে একটি ইমোজি বেছে নিন:',
                              'Did your mood improve at all? Tap an emoji to update:',
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: moodOptions.map((m) {
                              return Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 3),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () async {
                                      final reply = await ref
                                          .read(chatbotProvider.notifier)
                                          .submitMoodRecheck(m.score);
                                      _scrollToBottom();
                                      if (_voiceAloudEnabled) {
                                        final loc = ref.read(localeProvider);
                                        await ref
                                            .read(voiceControllerProvider.notifier)
                                            .speak(
                                              reply.localizedText(loc),
                                              locale: loc,
                                              tag: 'chat_aloud_${reply.id}',
                                            );
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                        horizontal: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? AppColors.darkCard
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: primary.withValues(alpha: 0.3),
                                        ),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            m.emoji,
                                            style: const TextStyle(fontSize: 24),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            s.tr(m.bn, m.en),
                                            textAlign: TextAlign.center,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final msg = chat.messages[index];
                if (msg.isUser) {
                  return Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12, left: 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: primary,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(18),
                          topRight: Radius.circular(18),
                          bottomLeft: Radius.circular(18),
                          bottomRight: Radius.circular(4),
                        ),
                      ),
                      child: Text(
                        msg.text,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: isDark ? AppColors.darkCanvas : Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                }

                // Assistant Message Card (Crimson Urgent Card if Red Flag, else Clinical Card)
                final isRedFlag = msg.redFlagMatch != null;
                final displayText = msg.localizedText(locale);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14, right: 16),
                  child: AccessibleCard(
                    backgroundColor: isRedFlag
                        ? (isDark
                              ? AppColors.darkAlertBg
                              : AppColors.alertCrimsonLight)
                        : null,
                    borderColor: isRedFlag ? AppColors.alertCrimson : null,
                    borderWidth: isRedFlag ? 1.8 : 1.0,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const ShuchonaLogo(size: 28),
                            const SizedBox(width: 8),
                            Expanded(
                              child: SeverityBadge(
                                label: s.tr(
                                  msg.sourceBadgeBn ?? 'সূচনা গাইড',
                                  msg.sourceBadgeEn ?? 'SHUCHONA Guidance',
                                ),
                                tone: isRedFlag
                                    ? BadgeTone.crimsonAlert
                                    : BadgeTone.clinicalTeal,
                                icon: isRedFlag
                                    ? Icons.warning_amber_rounded
                                    : Icons.verified_rounded,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          displayText,
                          style: Theme.of(context).textTheme.bodyLarge
                              ?.copyWith(
                                fontWeight: isRedFlag
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                        ),
                        if (isRedFlag) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.alertCrimson,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(56, 44),
                                ),
                                onPressed: () =>
                                    FindCareNotifier.dialPhoneNumber(
                                      msg.redFlagMatch?.recommendedHelpline ??
                                          AppConstants.shasthoBatayonHelpline,
                                    ),
                                icon: const Icon(Icons.call_rounded, size: 18),
                                label: Text(s.call16263),
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.alertCrimson,
                                  side: const BorderSide(
                                    color: AppColors.alertCrimson,
                                  ),
                                  minimumSize: const Size(56, 44),
                                ),
                                onPressed: () {
                                  ref
                                      .read(findCareProvider.notifier)
                                      .toggleFreeBloodTestFilter(false);
                                  context.push('/care?tab=clinics');
                                },
                                icon: const Icon(
                                  Icons.local_hospital_rounded,
                                  size: 18,
                                ),
                                label: Text(s.findClinic),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Pinned Compact Disclaimer
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 4),
            child: const MandatoryDisclaimerBanner(showListenButton: false),
          ),

          // Voice Waveform + Push-to-Talk Bar
          Container(
            padding: EdgeInsets.fromLTRB(gutter, 10, gutter, 16),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkCard : AppColors.lightCard,
              border: Border(
                top: BorderSide(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (voice.isListening) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        VoiceWaveformWidget(
                          isActive: true,
                          soundLevel: voice.soundLevel,
                          color: AppColors.alertCrimson,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            s.tr('শুনছি... কথা বলুন', 'Listening... Speak now'),
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  color: AppColors.alertCrimson,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ] else if (voice.statusMessage != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        voice.statusMessage!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.cautionAmber,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  Row(
                    children: [
                      // Big 56x56 Push-to-Talk Mic Button
                      SizedBox(
                        width: 56,
                        height: 56,
                        child: Tooltip(
                          message: voice.isListening
                              ? s.tr('কথা বলা থামান', 'Stop recording')
                              : s.tr('কথা বলুন', 'Speak'),
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              padding: EdgeInsets.zero,
                              backgroundColor: voice.isListening
                                  ? AppColors.alertCrimson
                                  : primary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed: _toggleVoiceListening,
                            child: Icon(
                              voice.isListening
                                  ? Icons.stop_rounded
                                  : Icons.mic_rounded,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          textInputAction: TextInputAction.send,
                          onSubmitted: _submitText,
                          decoration: InputDecoration(
                            hintText: s.tr(
                              'প্রশ্ন লিখুন',
                              'Type your question',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 56,
                        height: 56,
                        child: IconButton.filled(
                          tooltip: s.tr('পাঠান', 'Send'),
                          style: IconButton.styleFrom(
                            backgroundColor: AppColors.secondaryEmeraldDark,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: () => _submitText(_controller.text),
                          icon: const Icon(Icons.send_rounded, size: 24),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
