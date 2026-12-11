import 'dart:async';

import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/group_models.dart';
import '../../models/recipe_models.dart';
import '../../providers/group_provider.dart';
import '../../providers/grocery_provider.dart';
import '../../providers/list_provider.dart' show grocerySeedProvider;
import '../../providers/recipe_provider.dart';
import '../../repositories/outbox_error_classifier.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../services/recipe_service.dart'
    show NoRecipeInText, TextImportUnsupported, VideoWithoutRecipe;
import '../../services/scan/grocery_suggestion_service.dart';
import '../../services/scan/recipe_text_parser.dart';
import '../../services/scan/scan_models.dart' show OcrLine;
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/haptics.dart';
import '../../utils/active_group_context.dart';
import '../../utils/list_composer_parser.dart';
import '../../utils/recipe_ingredient_sections.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_input.dart';
import '../../widgets/app_switch.dart';
import '../../widgets/chip.dart';
import '../../widgets/mitlist_app_bar.dart';

import '../../widgets/app_toast.dart';
import '../../widgets/recipe_import_queue_listener.dart';
import '../scanner/document_photo_reader.dart';

/// A saved recipe opened in the form to be edited, with the ingredients and
/// steps it starts from (what its detail page shows).
class RecipeEditStart {
  const RecipeEditStart({
    required this.recipe,
    this.ingredients = const [],
    this.steps = const [],
  });

  final Recipe recipe;
  final List<RecipeIngredient> ingredients;
  final List<RecipeStep> steps;
}

class RecipeCreationScreen extends ConsumerStatefulWidget {
  final String? initialTitle;
  final String? initialIngredients;
  final String? initialSteps;

  const RecipeCreationScreen({
    super.key,
    this.startManual = false,
    this.startWithLink = false,
    this.initialTitle,
    this.initialIngredients,
    this.initialSteps,
    this.initialUrl,
    this.initialText,
    this.editing,
  });

  /// A recipe link to import as the screen opens, from a share or a link.
  final String? initialUrl;

  /// A recipe's text to import as the screen opens, from a share.
  final String? initialText;

  /// Edits this saved recipe instead of making a new one: the form opens
  /// filled in, and Save sends only what changed.
  final RecipeEditStart? editing;

  /// Open on "write it yourself", skipping the choice of how to start.
  final bool startManual;

  /// Open on "import from a link", skipping the choice of how to start.
  final bool startWithLink;

  @override
  ConsumerState<RecipeCreationScreen> createState() =>
      _RecipeCreationScreenState();
}

enum _RecipeEntryMode { url, manual }

/// What the form holds, compared field by field to tell an edit's changes.
typedef _RecipeFormValues = ({
  String title,
  String notes,
  List<String> ingredients,
  List<String> steps,
  String prep,
  String cook,
  String servings,
  List<String> tags,
  String nutrition,
  bool share,
});

class _RecipeCreationScreenState extends ConsumerState<RecipeCreationScreen> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _ingredientsController = TextEditingController();
  final TextEditingController _stepsController = TextEditingController();
  final TextEditingController _tagsController = TextEditingController();
  final TextEditingController _nutritionController = TextEditingController();
  final TextEditingController _prepTimeController = TextEditingController();
  final TextEditingController _cookTimeController = TextEditingController();
  final TextEditingController _servingsController =
      TextEditingController(text: '1');

  /// Whether to share the new recipe with the active household. Backed by a
  /// real group id at save time — the old flag set a server-wide public bit
  /// while this switch promised household-only sharing. On by default: the
  /// kitchen is a shared space, and a first recipe nobody else could see read
  /// as broken. Without a household it has nobody to share with and saves
  /// private.
  bool _shareWithHousehold = true;
  bool _isSaving = false;
  bool _isScraping = false;

  /// Null while the person is still choosing how to start.
  late _RecipeEntryMode? _mode = widget.editing != null ||
          widget.startManual ||
          widget.initialTitle != null ||
          widget.initialIngredients != null ||
          widget.initialSteps != null
      ? _RecipeEntryMode.manual
      : (widget.startWithLink ? _RecipeEntryMode.url : null);
  bool _showMoreDetails = false;
  List<Group> _groups = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialTitle != null) {
      _titleController.text = widget.initialTitle!;
    }
    if (widget.initialIngredients != null) {
      _ingredientsController.text = widget.initialIngredients!;
    }
    if (widget.initialSteps != null) {
      _stepsController.text = widget.initialSteps!;
    }
    final editing = widget.editing;
    if (editing != null) _fillFrom(editing);
    _start = _values();
    final initialUrl = widget.initialUrl?.trim() ?? '';
    final initial =
        initialUrl.isNotEmpty ? initialUrl : widget.initialText?.trim() ?? '';
    if (initial.isNotEmpty) {
      _mode = _RecipeEntryMode.url;
      _urlController.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_onScrape());
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadGroups());
  }

  Future<void> _loadGroups() async {
    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      if (mounted) setState(() => _groups = groups);
    } catch (_) {}
  }

  // Scraped metadata
  String _scrapedAuthor = '';
  double _scrapedRatingValue = 0;
  int _scrapedRatingCount = 0;
  String _scrapedSourceUrl = '';
  String _scrapedVideoUrl = '';
  List<String> _scrapedImageOptions = [];
  String? _selectedImageUrl;
  List<String> _scrapedEquipment = [];
  Map<String, dynamic>? _scrapedNutrition;
  List<RecipeClipIngredient> _scrapedIngredients = [];

  /// The video last imported had no written recipe: its title, picture and
  /// link are filled, and a caption pasted next is read as its recipe.
  RecipeClipResponse? _videoWithoutRecipe;
  final _videoNoteKey = GlobalKey();

  /// The page's total time. The form asks only prep and cook, and a total is
  /// not their sum, so it is kept as the page gave it.
  int _scrapedTotalTime = 0;

  /// The form as it opened; an edit sends what differs from it.
  late final _RecipeFormValues _start;

  _RecipeFormValues _values() => (
        title: _titleController.text.trim(),
        notes: _descriptionController.text.trim(),
        ingredients: _controllerLines(_ingredientsController),
        steps: _controllerLines(_stepsController),
        prep: _prepTimeController.text.trim(),
        cook: _cookTimeController.text.trim(),
        servings: _servingsController.text.trim(),
        tags: _tagList(),
        nutrition: _nutritionController.text.trim(),
        share: _shareWithHousehold,
      );

  static bool _sameForm(_RecipeFormValues a, _RecipeFormValues b) =>
      a.title == b.title &&
      a.notes == b.notes &&
      listEquals(a.ingredients, b.ingredients) &&
      listEquals(a.steps, b.steps) &&
      a.prep == b.prep &&
      a.cook == b.cook &&
      a.servings == b.servings &&
      listEquals(a.tags, b.tags) &&
      a.nutrition == b.nutrition &&
      a.share == b.share;

  /// The lines the form shows for a saved ingredient: the words it was
  /// written with, else its amount, unit and name.
  static String _ingredientLine(RecipeIngredient ingredient) {
    final raw = ingredient.rawText.trim();
    if (raw.isNotEmpty) return raw;
    final amount =
        ingredient.quantity > 0 ? _amountText(ingredient.quantity) : '';
    return [amount, ingredient.unit.trim(), ingredient.name.trim()]
        .where((part) => part.isNotEmpty)
        .join(' ');
  }

  static String _stepLine(RecipeStep step) => step.description.trim().isNotEmpty
      ? step.description.trim()
      : step.name.trim();

  static String _amountText(double amount) => amount == amount.roundToDouble()
      ? amount.toInt().toString()
      : amount.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '');

  void _fillFrom(RecipeEditStart editing) {
    final recipe = editing.recipe;
    _titleController.text = recipe.title;
    _descriptionController.text = recipe.description;
    _ingredientsController.text = editing.ingredients
        .map(_ingredientLine)
        .where((line) => line.isNotEmpty)
        .join('\n');
    _stepsController.text = editing.steps
        .map(_stepLine)
        .where((line) => line.isNotEmpty)
        .join('\n');
    if (recipe.prepTime > 0) _prepTimeController.text = '${recipe.prepTime}';
    if (recipe.cookTime > 0) _cookTimeController.text = '${recipe.cookTime}';
    _servingsController.text = '${recipe.servings > 0 ? recipe.servings : 1}';
    _tagsController.text = recipe.tags.join(', ');
    _shareWithHousehold = recipe.isSharedWithHousehold;
    // What the recipe already has is in view, not folded away.
    _showMoreDetails = recipe.description.trim().isNotEmpty ||
        recipe.prepTime > 0 ||
        recipe.cookTime > 0 ||
        recipe.servings > 1 ||
        recipe.tags.isNotEmpty;
  }

  bool get _isDirty {
    if (widget.editing != null) return !_sameForm(_values(), _start);
    return _titleController.text.trim().isNotEmpty ||
        _urlController.text.trim().isNotEmpty ||
        _ingredientsController.text.trim().isNotEmpty ||
        _stepsController.text.trim().isNotEmpty ||
        _descriptionController.text.trim().isNotEmpty ||
        _tagsController.text.trim().isNotEmpty ||
        _nutritionController.text.trim().isNotEmpty ||
        _prepTimeController.text.trim().isNotEmpty ||
        _cookTimeController.text.trim().isNotEmpty ||
        _servingsController.text.trim() != '1' ||
        _selectedImageUrl != null;
  }

  Future<bool> _onWillPop() async {
    final l10n = AppLocalizations.of(context)!;
    if (!_isDirty) return true;
    final editing = widget.editing != null;
    final result = await showAppDialog<bool>(
      context: context,
      title: editing
          ? l10n.appBottomSheetDiscardTitle
          : l10n.recipeCreationDiscardTitle,
      body: Text(editing
          ? l10n.appBottomSheetDiscardBody
          : l10n.recipeCreationDiscardBody),
      actions: [
        AppButton(
          text: l10n.recipeCreationKeepEditing,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.recipeCreationDiscard,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    return result == true;
  }

  bool get _hasTitle => _titleController.text.trim().isNotEmpty;
  bool get _hasUrl => _urlController.text.trim().isNotEmpty;
  bool get _canCreate =>
      !_isSaving &&
      switch (_mode) {
        _RecipeEntryMode.url => _hasUrl || _hasTitle,
        _RecipeEntryMode.manual => _hasTitle,
        null => false,
      };

  bool get _canScrape => _mode == _RecipeEntryMode.url && _hasUrl && !_isSaving;

  static final _singleLink = RegExp(r'^https?://\S+$');
  static final _anyLink = RegExp(r'https?://[^\s<>"]+');

  /// The link in the field, or null when it holds a recipe's text.
  String? get _fieldLink {
    final input = _urlController.text.trim();
    return _singleLink.hasMatch(input) ? input : null;
  }

  /// Imports what the field holds: a link is read from its page, anything
  /// else as a recipe written out.
  Future<void> _onScrape() async {
    final input = _urlController.text.trim();
    if (input.isEmpty) return;
    final link = _fieldLink;
    await _import(link: link, text: link == null ? input : null);
  }

  Future<void> _import({String? link, String? text}) async {
    if (_isScraping || _isSaving) return;
    setState(() => _isScraping = true);
    try {
      final recipeService = await ref.read(recipeServiceProviderAsync.future);
      final clip = text != null
          ? await recipeService.clipRecipeFromText(
              text,
              sourceUrl: _videoWithoutRecipe?.sourceUrl ??
                  _anyLink.firstMatch(text)?.group(0),
            )
          : await recipeService.clipRecipeFromUrl(link!);
      if (!mounted) return;
      _fillFromClip(clip);
      setState(() {
        _isScraping = false;
        _videoWithoutRecipe = null;
      });

      final stepCount = clip.instructionsMd
          .split('\n\n')
          .where((s) => s.trim().isNotEmpty)
          .length;
      final l10n = AppLocalizations.of(context)!;
      AppToast.success(
        context,
        l10n.recipeCreationImportedCounts(clip.ingredients.length, stepCount),
      );
    } on VideoWithoutRecipe catch (video) {
      // Nothing is saved: the form keeps the video's title, picture and
      // link, and the note under the field offers to read its caption.
      if (!mounted) return;
      _fillFromClip(video.clip);
      setState(() {
        _isScraping = false;
        _videoWithoutRecipe = video.clip;
      });
      // The note sits below the options; bring it into view.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final note = _videoNoteKey.currentContext;
        if (note == null || !note.mounted) return;
        unawaited(Scrollable.ensureVisible(
          note,
          duration: MitlistAnimations.resolve(note, MitlistAnimations.medium),
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isScraping = false);
      if (text != null) {
        _onTextImportFailed(text, e);
        return;
      }
      final l10n = AppLocalizations.of(context)!;
      // Importing reads the page on the server, so it needs a connection;
      // offline, say that rather than blaming the link, and offer to import
      // it once the connection is back. Writing the recipe by hand still
      // works offline.
      if (classifyOutboxError(e) != OutboxErrorDisposition.unreachable) {
        AppToast.error(context, l10n.recipeCreationCouldNotFetch);
        return;
      }
      AppToast.error(
        context,
        l10n.commonCheckConnection,
        actionLabel: l10n.recipeImportWhenOnline,
        onAction: () async {
          if (!await queueRecipeLinks(context, ref, [link!])) return;
          if (mounted) context.pop();
        },
      );
    }
  }

  /// A text the server could not read into a recipe. Out of reach, or on a
  /// server from before reading text, the phone reads it instead, as it
  /// reads a photographed recipe.
  void _onTextImportFailed(String text, Object error) {
    final l10n = AppLocalizations.of(context)!;
    if (error is NoRecipeInText) {
      AppToast.error(context, l10n.recipeImportTextNoRecipe);
      return;
    }
    final offline =
        classifyOutboxError(error) == OutboxErrorDisposition.unreachable;
    if (error is! TextImportUnsupported && !offline) {
      AppToast.error(context, l10n.commonSomethingWentWrong);
      return;
    }
    final draft = const RecipeTextParser().parse([
      for (final line in text.split('\n')) OcrLine(text: line),
    ]);
    if (draft.isEmpty) {
      AppToast.error(
        context,
        offline ? l10n.commonCheckConnection : l10n.recipeImportTextUnsupported,
      );
      return;
    }
    _fillFromDraft(draft);
    AppToast.info(
      context,
      offline
          ? l10n.recipeImportTextReadOffline
          : l10n.recipeImportTextReadOnDevice,
    );
  }

  /// Reads the copied caption of a video that had no written recipe.
  Future<void> _pasteCaption() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final caption = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (caption.isEmpty || _singleLink.hasMatch(caption)) {
      AppToast.info(
        context,
        AppLocalizations.of(context)!.recipeImportCopyCaptionFirst,
      );
      return;
    }
    await _import(text: caption);
  }

  /// Fills the fields still empty from [clip]. After a video with no
  /// written recipe, its picture, link and author stay when the caption's
  /// recipe has none.
  void _fillFromClip(RecipeClipResponse clip) {
    if (_titleController.text.trim().isEmpty && clip.title.trim().isNotEmpty) {
      _titleController.text = clip.title.trim();
    }

    if (clip.description.trim().isNotEmpty &&
        _descriptionController.text.trim().isEmpty) {
      _descriptionController.text = clip.description.trim();
    }

    if (clip.prepTimeMinutes != null &&
        clip.prepTimeMinutes! > 0 &&
        _prepTimeController.text.trim().isEmpty) {
      _prepTimeController.text = clip.prepTimeMinutes.toString();
    }
    if (clip.cookTimeMinutes != null &&
        clip.cookTimeMinutes! > 0 &&
        _cookTimeController.text.trim().isEmpty) {
      _cookTimeController.text = clip.cookTimeMinutes.toString();
    }
    final servings = clip.servingCount;
    if (servings != null && _servingsController.text.trim() == '1') {
      _servingsController.text = servings.toString();
    }

    if (_ingredientsController.text.trim().isEmpty &&
        clip.ingredients.isNotEmpty) {
      _ingredientsController.text =
          clip.ingredients.map((i) => i.rawText).join('\n');
    }

    if (_stepsController.text.trim().isEmpty &&
        clip.instructionsMd.trim().isNotEmpty) {
      _stepsController.text = clip.instructionsMd
          .split('\n\n')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .join('\n');
    }

    if (_tagsController.text.trim().isEmpty && clip.tags.isNotEmpty) {
      _tagsController.text = clip.tags.join(', ');
    }

    final keep = _videoWithoutRecipe != null;
    String kept(String next, String current) =>
        keep && next.isEmpty ? current : next;
    _scrapedAuthor = kept(clip.author, _scrapedAuthor);
    _scrapedRatingValue = clip.ratingValue;
    _scrapedRatingCount = clip.ratingCount;
    _scrapedSourceUrl = kept(clip.sourceUrl, _scrapedSourceUrl);
    _scrapedVideoUrl = kept(clip.videoUrl, _scrapedVideoUrl);
    if (!keep || clip.imageOptions.isNotEmpty) {
      _scrapedImageOptions = clip.imageOptions;
    }
    if (!keep || clip.imageUrl != null) _selectedImageUrl = clip.imageUrl;
    _scrapedEquipment = clip.equipment;
    _scrapedNutrition = clip.nutrition;
    _scrapedIngredients = clip.ingredients;
    _scrapedTotalTime = clip.totalTimeMinutes ?? 0;
  }

  Future<void> _onCreate() async {
    if (!_canCreate) return;

    setState(() => _isSaving = true);

    try {
      final l10n = AppLocalizations.of(context)!;
      // Saved locally and queued: works offline, syncs when it can.
      final recipeRepo = await ref.read(recipeRepositoryProvider.future);
      // The field holds a link, or the recipe's text when it was pasted.
      final url = _fieldLink ?? '';
      final title = _titleController.text.trim().isEmpty
          ? _titleFromUrl(url, l10n)
          : _titleController.text.trim();
      // Ingredients keep the words the person wrote. Swapping in the matched
      // catalog name renamed "Kaffee" to "Coffee" and "cheese" to "Cheese
      // Dip"; linking happens where the items land on a list instead.
      final ingredients = _buildIngredients();
      final shareGroupId = _shareWithHousehold ? _activeGroupId() : null;

      await recipeRepo.createRecipeOfflineFirst(
        CreateRecipeRequest(
          title: title,
          description: _buildDescription(url, l10n),
          descriptionShort: _descriptionController.text.trim(),
          author: _scrapedAuthor,
          ratingValue: _scrapedRatingValue,
          ratingCount: _scrapedRatingCount,
          nutritionJson:
              _scrapedNutrition != null ? jsonEncode(_scrapedNutrition) : '',
          videoUrl: _scrapedVideoUrl,
          equipmentJson:
              _scrapedEquipment.isNotEmpty ? jsonEncode(_scrapedEquipment) : '',
          sourceUrl: url.isNotEmpty ? url : _scrapedSourceUrl,
          prepTime: _parsePositiveInt(_prepTimeController.text) ?? 0,
          cookTime: _parsePositiveInt(_cookTimeController.text) ?? 0,
          totalTime: _scrapedTotalTime,
          servings: _parsePositiveInt(_servingsController.text) ?? 1,
          imageUrl: _selectedImageUrl,
          imageOptions: _scrapedImageOptions,
          tags: _tagsController.text.trim().isNotEmpty
              ? _tagsController.text
                  .split(',')
                  .map((t) => t.trim())
                  .where((t) => t.isNotEmpty)
                  .toList()
              : const [],
          visibility: shareGroupId != null
              ? RecipeVisibility.household
              : RecipeVisibility.private,
          groupId: shareGroupId,
          ingredients: ingredients,
          steps: _buildSteps(),
        ),
      );

      if (!mounted) return;
      if (context.mounted) context.pop(true);
      AppToast.success(context, l10n.recipeCreationCreated);
      unawaited(Haptics.success());
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() => _isSaving = false);
      AppToast.error(context, l10n.recipeCreationCouldNotCreate);
    }
  }

  /// Saves an edit: only the fields that differ from how the form opened,
  /// and the ingredients or steps whole when any of their lines changed.
  Future<void> _onSave() async {
    final editing = widget.editing!;
    if (!_canCreate) return;
    final now = _values();
    final l10n = AppLocalizations.of(context)!;
    final start = _start;
    final notesChanged =
        now.notes != start.notes || now.nutrition != start.nutrition;
    String? shareGroupId;
    if (now.share && now.share != start.share) {
      shareGroupId = editing.recipe.groupId ?? _activeGroupId();
    }
    final shareChanged =
        now.share != start.share && (!now.share || shareGroupId != null);
    final edit = UpdateRecipeRequest(
      title: now.title != start.title ? now.title : null,
      description: notesChanged ? _buildDescription('', l10n) : null,
      descriptionShort: notesChanged ? now.notes : null,
      prepTime: now.prep != start.prep
          ? _parsePositiveInt(_prepTimeController.text) ?? 0
          : null,
      cookTime: now.cook != start.cook
          ? _parsePositiveInt(_cookTimeController.text) ?? 0
          : null,
      servings: now.servings != start.servings
          ? _parsePositiveInt(_servingsController.text) ?? 1
          : null,
      tags: listEquals(now.tags, start.tags) ? null : now.tags,
      visibility: shareChanged
          ? (now.share ? RecipeVisibility.household : RecipeVisibility.private)
          : null,
      groupId: shareChanged && now.share ? shareGroupId : null,
      ingredients: listEquals(now.ingredients, start.ingredients)
          ? null
          : _editedIngredients(editing),
      steps: listEquals(now.steps, start.steps) ? null : _editedSteps(editing),
    );
    if (edit.isEmpty) {
      context.pop(false);
      return;
    }

    setState(() => _isSaving = true);
    try {
      // Saved locally and queued, like a new recipe: works offline.
      final recipeRepo = await ref.read(recipeRepositoryProvider.future);
      await recipeRepo.updateRecipeOfflineFirst(editing.recipe, edit);
      if (!mounted) return;
      context.pop(true);
      AppToast.success(context, l10n.recipeEditSaved);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppToast.error(context, l10n.recipeEditCouldNotSave);
    }
  }

  /// The edited ingredient list. A line left as it was keeps the saved
  /// ingredient as it is (its parsed amount, unit and name); a new or
  /// changed line is read the way a new recipe's are.
  List<CreateIngredientRequest> _editedIngredients(RecipeEditStart editing) {
    final saved = <String, RecipeIngredient>{
      for (final ingredient in editing.ingredients)
        _stripPrefix(_ingredientLine(ingredient)): ingredient,
    };
    return [
      for (final line in _controllerLines(_ingredientsController))
        if (saved[line] case final ingredient?)
          CreateIngredientRequest(
            name: ingredient.name,
            quantity:
                ingredient.quantity > 0 ? _amountText(ingredient.quantity) : '',
            unit: ingredient.unit,
            rawText: ingredient.rawText,
          )
        else
          _parseIngredientLine(line),
    ];
  }

  List<CreateStepRequest> _editedSteps(RecipeEditStart editing) {
    final saved = <String, RecipeStep>{
      for (final step in editing.steps) _stripPrefix(_stepLine(step)): step,
    };
    return [
      for (final line in _controllerLines(_stepsController))
        if (saved[line] case final step?)
          CreateStepRequest(name: step.name, description: step.description)
        else
          CreateStepRequest(description: line),
    ];
  }

  List<String> _tagList() => _tagsController.text
      .split(',')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toList();

  String _titleFromUrl(String url, AppLocalizations l10n) {
    final fallback = url.replaceFirst(RegExp(r'^https?://'), '');
    final host = Uri.tryParse(url)?.host;
    if (host == null || host.isEmpty) {
      return fallback.isEmpty ? l10n.recipeCreationImportedTitle : fallback;
    }
    return l10n.recipeCreationFromHost(host.replaceFirst('www.', ''));
  }

  String _buildDescription(String url, AppLocalizations l10n) {
    final parts = <String>[];
    if (_descriptionController.text.trim().isNotEmpty) {
      parts.add(_descriptionController.text.trim());
    }
    if (_nutritionController.text.trim().isNotEmpty &&
        _scrapedNutrition == null) {
      parts.add(l10n.recipeCreationNutrition(_nutritionController.text.trim()));
    }
    return parts.join('\n\n');
  }

  // Strips common list prefixes: "- ", "* ", "• ", "1. ", "1) ", "Step 1: " etc.
  static final _listPrefixRe = RegExp(
    r'^(?:Step\s+\d+[:.)\s]\s*|\d+[.)]\s*|[-*•]\s*)',
    caseSensitive: false,
  );

  static String _stripPrefix(String line) =>
      line.trim().replaceFirst(_listPrefixRe, '').trim();

  /// Reads a photographed recipe card or cookbook page on the device and
  /// fills the form with it. Like a link import, it only fills fields that
  /// are still empty, so nothing typed is lost.
  Future<void> _readFromPhoto() async {
    final l10n = AppLocalizations.of(context)!;
    final photo = await captureDocumentPhoto(
      context,
      ref,
      title: l10n.recipePhotoTitle,
      readingMessage: l10n.recipePhotoReading,
      interpret: (lines) async => const RecipeTextParser().parse(lines),
    );
    if (photo == null || !mounted) return;
    final draft = photo.result;
    if (draft.isEmpty) {
      AppToast.error(context, l10n.recipePhotoNothingFound);
      return;
    }
    _fillFromDraft(draft);
    AppToast.success(
      context,
      l10n.recipePhotoRead(draft.ingredients.length, draft.steps.length),
    );
  }

  /// Fills the fields still empty from a recipe read on the device, and
  /// moves to writing it in, where they show.
  void _fillFromDraft(RecipeDraft draft) {
    setState(() {
      _mode = _RecipeEntryMode.manual;
      if (draft.title != null && _titleController.text.trim().isEmpty) {
        _titleController.text = draft.title!;
      }
      if (draft.ingredients.isNotEmpty &&
          _ingredientsController.text.trim().isEmpty) {
        _scrapedIngredients = [];
        _ingredientsController.text = draft.ingredients.join('\n');
      }
      if (draft.steps.isNotEmpty && _stepsController.text.trim().isEmpty) {
        _stepsController.text = draft.steps.join('\n');
      }
    });
  }

  List<String> _controllerLines(TextEditingController controller) {
    return controller.text
        .split('\n')
        .map(_stripPrefix)
        .where((line) => line.isNotEmpty)
        .toList();
  }

  void _setControllerLines(
    TextEditingController controller,
    List<String> lines,
  ) {
    final text = lines
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .join('\n');
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {});
  }

  void _setIngredientLines(List<String> lines) {
    _setControllerLines(_ingredientsController, lines);
  }

  /// Lines left as the import read them keep their amount, note and group;
  /// edited and added lines are read again.
  List<CreateIngredientRequest> _buildIngredients() {
    return ingredientsFromLines(
      _controllerLines(_ingredientsController),
      imported: _scrapedIngredients,
      lineOf: _stripPrefix,
      parse: _parseIngredientLine,
    );
  }

  static CreateIngredientRequest _parseIngredientLine(String line) {
    final parsed = parseComposerItem(line);
    return CreateIngredientRequest(
      name: parsed.name,
      quantity: parsed.quantity == 1
          ? ''
          : parsed.quantity
              .toStringAsFixed(2)
              .replaceAll(RegExp(r'0+$'), '')
              .replaceAll(RegExp(r'\.$'), ''),
      unit: parsed.unit,
      rawText: line,
    );
  }

  /// The household a shared recipe would land in: the one the user is
  /// currently looking at, falling back to their only household.
  Group? _activeGroup() {
    final id = _activeGroupId();
    if (id == null) return null;
    for (final g in _groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  String? _activeGroupId() =>
      resolveActiveGroupId(_groups, ref.read(currentGroupIdProvider));

  List<CreateStepRequest> _buildSteps() {
    final text = _stepsController.text.trim();
    if (text.isEmpty) return const [];
    return text
        .split('\n')
        .map(_stripPrefix)
        .where((line) => line.isNotEmpty)
        .map((line) => CreateStepRequest(description: line))
        .toList();
  }

  int? _parsePositiveInt(String value) {
    final parsed = int.tryParse(value.trim());
    if (parsed == null || parsed <= 0) {
      return null;
    }
    return parsed;
  }

  @override
  void dispose() {
    _urlController.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
    _ingredientsController.dispose();
    _stepsController.dispose();
    _tagsController.dispose();
    _nutritionController.dispose();
    _prepTimeController.dispose();
    _cookTimeController.dispose();
    _servingsController.dispose();
    super.dispose();
  }

  /// A recipe needs a name to be saved; a link alone names it after its site.
  bool get _canCreateNow => _canCreate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final mode = _mode;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final allowed = await _onWillPop();
        if (allowed && context.mounted) {
          context.pop();
        }
      },
      child: Scaffold(
        appBar: MitlistAppBar(
          title: Text(
            widget.editing != null
                ? l10n.recipeEditTitle
                : l10n.recipeCreationTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          showStandardActions: false,
          leading: IconButton(
            icon: const AppIcon(name: 'xMark'),
            tooltip: l10n.commonClose,
            onPressed: () async {
              final allowed = await _onWillPop();
              if (allowed && context.mounted) {
                context.pop();
              }
            },
          ),
        ),
        // One page: how to start, then the recipe itself. The three-step
        // wizard (Source, Details, Content) asked for times, servings and tags
        // before the first ingredient, behind Next buttons that did nothing
        // until a field was filled.
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(MitlistSpacing.md),
                child: AnimatedSwitcher(
                  duration: MitlistAnimations.resolve(
                      context, MitlistAnimations.fast),
                  child: mode == null
                      ? _buildChooser(colorScheme)
                      : _buildForm(colorScheme, mode),
                ),
              ),
            ),
            if (mode != null) _buildBottomBar(colorScheme),
          ],
        ),
      ),
    );
  }

  /// Three ways in, none picked for the person: preselecting the link left a
  /// newcomer facing an empty URL field and two buttons that did nothing.
  Widget _buildChooser(ColorScheme colorScheme) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      key: const ValueKey('chooser'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.recipeCreationStartHeadline,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: MitlistSpacing.lg),
        _buildEntryOption(
          colorScheme: colorScheme,
          icon: 'editNote',
          title: l10n.recipeCreationTypeItIn,
          subtitle: l10n.recipeCreationTypeItInDesc,
          selected: false,
          onTap: _isSaving ? null : () => _choose(_RecipeEntryMode.manual),
        ),
        const SizedBox(height: MitlistSpacing.sm),
        _buildEntryOption(
          colorScheme: colorScheme,
          icon: 'link',
          title: l10n.recipeCreationImportURL,
          subtitle: l10n.recipeCreationImportURLDesc,
          selected: false,
          onTap: _isSaving ? null : () => _choose(_RecipeEntryMode.url),
        ),
        if (canReadDocumentPhotos) ...[
          const SizedBox(height: MitlistSpacing.sm),
          _buildEntryOption(
            colorScheme: colorScheme,
            icon: 'camera',
            title: l10n.recipeCreationFromPhoto,
            subtitle: l10n.recipeCreationFromPhotoDesc,
            selected: false,
            onTap: _isSaving ? null : _readFromPhoto,
          ),
        ],
      ],
    );
  }

  void _choose(_RecipeEntryMode mode) {
    unawaited(Haptics.selection());
    setState(() => _mode = mode);
  }

  /// The recipe on one page: what most people fill (name, ingredients,
  /// steps) open, the rest folded under More details.
  Widget _buildForm(ColorScheme colorScheme, _RecipeEntryMode mode) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final group = _activeGroup();
    // Alone in the house the switch shares with nobody yet; the recipe is
    // saved for the household (the default) and housemates find it later.
    final offerShare = group == null || (group.memberCount ?? 2) > 1;
    return Column(
      key: const ValueKey('form'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (mode == _RecipeEntryMode.url) ...[
          ..._buildLinkFields(colorScheme),
          const SizedBox(height: MitlistSpacing.lg),
        ],
        AppInput(
          label: l10n.recipeCreationTitleInput,
          hint: l10n.recipeCreationTitleHint,
          controller: _titleController,
          textInputAction: TextInputAction.next,
          maxLength: 150,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: MitlistSpacing.lg),
        _RecipeLineEditor(
          title: l10n.recipeCreationIngredients,
          helperText: l10n.recipeCreationIngredientsHelper,
          addLabel: l10n.recipeCreationAddIngredient,
          emptyHint: l10n.recipeCreationIngredientHint,
          lines: _controllerLines(_ingredientsController),
          onChanged: _setIngredientLines,
          groceryGroupId: resolveActiveGroupId(
            _groups,
            ref.watch(currentGroupIdProvider),
          ),
        ),
        const SizedBox(height: MitlistSpacing.lg),
        _RecipeLineEditor(
          title: l10n.recipeCreationSteps,
          helperText: l10n.recipeCreationStepsHelper,
          addLabel: l10n.recipeCreationAddStep,
          emptyHint: l10n.recipeCreationStepHint,
          numbered: true,
          lines: _controllerLines(_stepsController),
          onChanged: (lines) => _setControllerLines(_stepsController, lines),
        ),
        const SizedBox(height: MitlistSpacing.lg),
        Semantics(
          button: true,
          expanded: _showMoreDetails,
          child: InkWell(
            onTap: () => setState(() => _showMoreDetails = !_showMoreDetails),
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(minHeight: MitlistSpacing.space11),
              child: Row(
                children: [
                  Text(
                    l10n.recipeCreationMoreDetails,
                    style: textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: MitlistSpacing.xs),
                  AnimatedRotation(
                    turns: _showMoreDetails ? 0.5 : 0,
                    duration: MitlistAnimations.resolve(
                        context, MitlistAnimations.fast),
                    curve: MitlistAnimations.easeMove,
                    child: Icon(
                      Icons.expand_more,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: MitlistAnimations.resolve(context, MitlistAnimations.fast),
          curve: MitlistAnimations.easeMove,
          alignment: Alignment.topCenter,
          child: _showMoreDetails
              ? Padding(
                  padding: const EdgeInsets.only(top: MitlistSpacing.sm),
                  child: _buildMoreDetails(),
                )
              : const SizedBox(width: double.infinity),
        ),
        if (offerShare) ...[
          const SizedBox(height: MitlistSpacing.md),
          AppSwitchListTile(
            title: l10n.recipeCreationSaveForHousehold,
            // Without a household there is nobody to share with, so the switch
            // is disabled and says so rather than silently doing nothing.
            subtitle: group == null
                ? l10n.recipeCreationNoHousehold
                : (_shareWithHousehold
                    ? l10n.recipeCreationSharedWithHousehold(group.name)
                    : l10n.recipeCreationSaveForHouseholdPrivate),
            value: _shareWithHousehold && group != null,
            onChanged: _isSaving || group == null
                ? null
                : (value) => setState(() => _shareWithHousehold = value),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildLinkFields(ColorScheme colorScheme) {
    final l10n = AppLocalizations.of(context)!;
    return [
      AppInput(
        label: l10n.recipeCreationURLInput,
        hint: l10n.recipeCreationURLHint,
        controller: _urlController,
        keyboardType: TextInputType.multiline,
        minLines: 1,
        maxLines: 5,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: MitlistSpacing.sm),
      AppButton(
        size: AppButtonSize.sm,
        variant: AppButtonVariant.outline,
        color: AppButtonColor.neutral,
        text: _isScraping
            ? l10n.recipeCreationFetching
            : l10n.recipeCreationFetchDetails,
        isLoading: _isScraping,
        onPressed: _canScrape ? _onScrape : null,
      ),
      if (_videoWithoutRecipe != null)
        Column(
          key: _videoNoteKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: MitlistSpacing.sm),
            Text(
              _videoWithoutRecipe!.title,
              style: Theme.of(context).textTheme.titleSmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: MitlistSpacing.xs),
            Text(
              l10n.recipeImportVideoNoRecipe,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: MitlistSpacing.sm),
            AppButton(
              size: AppButtonSize.sm,
              variant: AppButtonVariant.outline,
              color: AppButtonColor.neutral,
              text: l10n.recipeImportPasteCaption,
              onPressed: _isScraping || _isSaving ? null : _pasteCaption,
            ),
          ],
        ),
      if (_scrapedImageOptions.length > 1) ...[
        const SizedBox(height: MitlistSpacing.md),
        Text(
          l10n.recipeCreationChooseImage,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: MitlistSpacing.sm),
        SizedBox(
          height: 80,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _scrapedImageOptions.length,
            separatorBuilder: (_, __) =>
                const SizedBox(width: MitlistSpacing.sm),
            itemBuilder: (context, index) {
              final imgUrl = _scrapedImageOptions[index];
              final isSelected = imgUrl == _selectedImageUrl;
              return Semantics(
                label: l10n.recipeCreationSelectImage(index + 1),
                button: true,
                child: GestureDetector(
                  onTap: () => setState(() => _selectedImageUrl = imgUrl),
                  child: Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: isSelected
                            ? colorScheme.primary
                            : colorScheme.surface,
                        width: 3,
                      ),
                      borderRadius: BorderRadius.zero,
                      image: DecorationImage(
                        // Decoded at the thumbnail's size, not the
                        // page's full photo.
                        image: ResizeImage.resizeIfNeeded(
                          (80 * MediaQuery.devicePixelRatioOf(context) * 1.5)
                              .round(),
                          null,
                          NetworkImage(imgUrl),
                        ),
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ] else if (_selectedImageUrl != null) ...[
        const SizedBox(height: MitlistSpacing.md),
        ClipRRect(
          borderRadius: BorderRadius.zero,
          child: Image.network(
            _selectedImageUrl!,
            height: 120,
            width: double.infinity,
            fit: BoxFit.cover,
            cacheWidth: (MediaQuery.sizeOf(context).width *
                    MediaQuery.devicePixelRatioOf(context) *
                    1.5)
                .round(),
            errorBuilder: (_, __, ___) => Container(
              color: colorScheme.surfaceContainerLow,
              child: const Center(
                child: AppIcon(name: 'restaurant', size: 48),
              ),
            ),
          ),
        ),
      ],
    ];
  }

  Widget _buildMoreDetails() {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppInput(
          label: l10n.recipeCreationNotesInput,
          hint: l10n.recipeCreationNotesHint,
          controller: _descriptionController,
          minLines: 2,
          maxLines: 4,
        ),
        const SizedBox(height: MitlistSpacing.md),
        // No sample numbers in the time fields: a grey "10" and "20" read as
        // values already filled in.
        Row(
          children: [
            Expanded(
              child: AppInput(
                label: l10n.recipeCreationPrepLabel,
                controller: _prepTimeController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
            ),
            const SizedBox(width: MitlistSpacing.md),
            Expanded(
              child: AppInput(
                label: l10n.recipeCreationCookLabel,
                controller: _cookTimeController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
            ),
          ],
        ),
        const SizedBox(height: MitlistSpacing.md),
        Row(
          children: [
            Expanded(
              child: AppInput(
                label: l10n.recipeCreationServingsLabel,
                controller: _servingsController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
              ),
            ),
            const SizedBox(width: MitlistSpacing.md),
            Expanded(
              child: AppInput(
                label: l10n.recipeCreationTagsInput,
                hint: l10n.recipeCreationTagsHint,
                controller: _tagsController,
                textInputAction: TextInputAction.next,
              ),
            ),
          ],
        ),
        const SizedBox(height: MitlistSpacing.md),
        AppInput(
          label: l10n.recipeCreationNutritionInput,
          hint: l10n.recipeCreationNutritionHint,
          controller: _nutritionController,
          minLines: 2,
          maxLines: 4,
        ),
      ],
    );
  }

  Widget _buildEntryOption({
    required ColorScheme colorScheme,
    required String icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    return AppCard(
      variant: selected ? AppCardVariant.outlined : AppCardVariant.soft,
      tint: selected ? AppCardTint.primary : AppCardTint.neutral,
      padding: AppCardPadding.md,
      interactive: onTap != null,
      onTap: onTap,
      semanticLabel: title,
      child: Row(
        children: [
          Container(
            width: MitlistSpacing.space11,
            height: MitlistSpacing.space11,
            decoration: BoxDecoration(
              color: selected
                  ? colorScheme.primaryContainer
                  : colorScheme.surfaceContainerHighest,
              border: Border.all(
                color: selected ? colorScheme.primary : colorScheme.outline,
                width: 2,
              ),
            ),
            child: Center(
              child: AppIcon(
                name: icon,
                size: 20,
                color: selected ? colorScheme.primary : colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: MitlistSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: selected
                            ? colorScheme.primary
                            : colorScheme.onSurface,
                      ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: MitlistSpacing.xs),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (selected)
            AppIcon(name: 'check', size: 18, color: colorScheme.primary),
        ],
      ),
    );
  }

  Widget _buildBottomBar(ColorScheme colorScheme) {
    final l10n = AppLocalizations.of(context)!;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: colorScheme.outlineVariant),
          ),
        ),
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: SizedBox(
          width: double.infinity,
          child: AppButton(
            text: switch ((widget.editing != null, _isSaving)) {
              (true, true) => l10n.commonSaving,
              (true, false) => l10n.commonSave,
              (false, true) => l10n.recipeCreationCreating,
              (false, false) => l10n.recipeCreationCreateRecipe,
            },
            variant: AppButtonVariant.solid,
            color: AppButtonColor.primary,
            size: AppButtonSize.lg,
            isLoading: _isSaving,
            onPressed: !_canCreateNow
                ? null
                : (widget.editing != null ? _onSave : _onCreate),
          ),
        ),
      ),
    );
  }
}

class _RecipeLineEditor extends ConsumerStatefulWidget {
  final String title;
  final String helperText;
  final String addLabel;
  final String emptyHint;
  final bool numbered;
  final List<String> lines;
  final ValueChanged<List<String>> onChanged;
  final String? groceryGroupId;

  const _RecipeLineEditor({
    required this.title,
    required this.helperText,
    required this.addLabel,
    required this.emptyHint,
    required this.lines,
    required this.onChanged,
    this.groceryGroupId,
    this.numbered = false,
  });

  @override
  ConsumerState<_RecipeLineEditor> createState() => _RecipeLineEditorState();
}

class _RecipeLineEditorState extends ConsumerState<_RecipeLineEditor> {
  final TextEditingController _draftController = TextEditingController();
  final FocusNode _draftFocusNode = FocusNode();
  late List<TextEditingController> _controllers;
  Timer? _suggestDebounce;
  List<GrocerySuggestion> _suggestions = const [];
  int _suggestGeneration = 0;

  @override
  void initState() {
    super.initState();
    _controllers =
        widget.lines.map((line) => TextEditingController(text: line)).toList();
    _draftController.addListener(_handleDraftChanged);
  }

  @override
  void didUpdateWidget(covariant _RecipeLineEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sameLines(widget.lines, _currentLines())) return;
    for (final controller in _controllers) {
      controller.dispose();
    }
    _controllers =
        widget.lines.map((line) => TextEditingController(text: line)).toList();
  }

  @override
  void dispose() {
    _suggestDebounce?.cancel();
    _draftController.removeListener(_handleDraftChanged);
    _draftFocusNode.dispose();
    _draftController.dispose();
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _handleDraftChanged() {
    if (mounted) setState(() {});
    _scheduleSuggestions();
  }

  void _scheduleSuggestions() {
    final groupId = widget.groceryGroupId;
    final query = parseComposerItem(_draftController.text).name.trim();
    final generation = ++_suggestGeneration;
    _suggestDebounce?.cancel();
    if (groupId == null || query.length < 2) {
      if (_suggestions.isNotEmpty && mounted) {
        setState(() => _suggestions = const []);
      }
      return;
    }
    _suggestDebounce = Timer(const Duration(milliseconds: 220), () async {
      try {
        await ref.read(grocerySeedProvider.future);
        final suggestions =
            await ref.read(grocerySuggestionServiceProvider).suggest(
                  query,
                  groupId,
                  suggestionContext: GrocerySuggestionContext.recipe,
                  limit: 5,
                );
        if (!mounted || generation != _suggestGeneration) return;
        setState(() => _suggestions = suggestions);
      } catch (_) {}
    });
  }

  void _selectSuggestion(GrocerySuggestion suggestion) {
    final typed = _draftController.text.trim();
    final parsed = parseComposerItem(typed);
    final label = GrocerySuggestionService.labelForSelection(
      parsed.name,
      suggestion.name,
    );
    final nameOffset = typed.lastIndexOf(parsed.name);
    final prefix = nameOffset <= 0 ? '' : typed.substring(0, nameOffset);
    final replacement = '$prefix$label';
    _draftController.value = TextEditingValue(
      text: replacement,
      selection: TextSelection.collapsed(offset: replacement.length),
    );
    setState(() => _suggestions = const []);
    _draftFocusNode.requestFocus();
  }

  bool get _canAddDraft => _draftController.text.trim().isNotEmpty;

  String _countLabel(AppLocalizations l10n) {
    final count = _controllers.length;
    return widget.numbered
        ? l10n.recipeDetailStepCount(count)
        : l10n.recipeDetailIngredientCount(count);
  }

  String _removeLabel(AppLocalizations l10n, int index) => widget.numbered
      ? l10n.recipeCreationRemoveStep(index)
      : l10n.recipeCreationRemoveIngredient(index);

  bool _sameLines(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  List<String> _currentLines() {
    return _controllers
        .map((controller) => controller.text.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }

  void _emit() {
    widget.onChanged(_currentLines());
  }

  void _addDraft() {
    final text = _draftController.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _controllers.add(TextEditingController(text: text));
      _draftController.clear();
    });
    _emit();
    _draftFocusNode.requestFocus();
  }

  void _removeAt(int index) {
    setState(() {
      final controller = _controllers.removeAt(index);
      controller.dispose();
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    // Deliberately not an AppCard: the ingredient and step editors are the
    // main body of this page, not asides. Boxing them nested a bordered card
    // inside the bordered page for the two sections the user is actually
    // filling in, and left them looking heavier than the plain inputs below.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.title,
                style: textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_controllers.isNotEmpty)
              Text(
                _countLabel(l10n),
                style: textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        const SizedBox(height: MitlistSpacing.xs),
        Text(
          widget.helperText,
          style: textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: MitlistSpacing.md),
        // No "No ingredients yet" box: the empty field right below already
        // says where the first one goes.
        for (var i = 0; i < _controllers.length; i++) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: MitlistSpacing.space7,
                height: MitlistSpacing.space11,
                alignment: Alignment.center,
                child: Text(
                  widget.numbered ? '${i + 1}' : '\u2022',
                  style: textTheme.labelMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: MitlistSpacing.xs),
              Expanded(
                child: AppInput(
                  hint: widget.emptyHint,
                  controller: _controllers[i],
                  minLines: 1,
                  maxLines: 3,
                  onChanged: (_) => _emit(),
                ),
              ),
              IconButton(
                tooltip: _removeLabel(l10n, i + 1),
                icon: const AppIcon(name: 'xMark', size: 18),
                onPressed: () => _removeAt(i),
              ),
            ],
          ),
          if (i != _controllers.length - 1)
            const SizedBox(height: MitlistSpacing.sm),
        ],
        const SizedBox(height: MitlistSpacing.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AppInput(
                hint: widget.emptyHint,
                controller: _draftController,
                focusNode: _draftFocusNode,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addDraft(),
              ),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            AppButton(
              text: widget.addLabel,
              size: AppButtonSize.sm,
              variant: AppButtonVariant.outline,
              icon: const AppIcon(name: 'plus', size: 16),
              semanticLabel: widget.addLabel,
              onPressed: _canAddDraft ? _addDraft : null,
            ),
          ],
        ),
        if (_suggestions.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.sm),
          Wrap(
            spacing: MitlistSpacing.xs,
            runSpacing: MitlistSpacing.xs,
            children: [
              for (final suggestion in _suggestions)
                AppChip(
                  label: suggestion.name,
                  onSelected: (_) => _selectSuggestion(suggestion),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
