// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get commonCancel => 'Cancelar';

  @override
  String get commonDelete => 'Eliminar';

  @override
  String get commonRetry => 'Reintentar';

  @override
  String get commonSave => 'Guardar';

  @override
  String get commonBack => 'Atrás';

  @override
  String get commonClose => 'Cerrar';

  @override
  String get commonNotNow => 'Ahora no';

  @override
  String get commonDone => 'Hecho';

  @override
  String get commonUndo => 'Deshacer';

  @override
  String get commonAdd => 'Añadir';

  @override
  String get commonConfirm => 'Confirmar';

  @override
  String get commonSearch => 'Buscar';

  @override
  String get commonRemove => 'Quitar';

  @override
  String get commonDismiss => 'Descartar';

  @override
  String get commonClear => 'Borrar';

  @override
  String get commonChange => 'Cambiar';

  @override
  String get commonCreate => 'Crear';

  @override
  String get commonRename => 'Renombrar';

  @override
  String get commonArchive => 'Archivar';

  @override
  String get commonOptions => 'Opciones';

  @override
  String get commonName => 'Nombre';

  @override
  String get commonDescription => 'Descripción';

  @override
  String get commonCopy => 'Copiar';

  @override
  String get commonListName => 'Nombre de la lista';

  @override
  String get commonSaving => 'Guardando…';

  @override
  String get commonAdding => 'Añadiendo…';

  @override
  String get commonDeleting => 'Eliminando…';

  @override
  String get commonNoHousehold => 'Aún no hay hogar';

  @override
  String get commonCreateJoinHousehold =>
      'Crea un hogar o únete a uno antes de añadir artículos.';

  @override
  String get commonGoToHouseholds => 'Ir a hogares';

  @override
  String get commonSomethingWentWrong => 'Algo salió mal';

  @override
  String get commonFailedToLoad => 'No se pudo cargar. Inténtalo de nuevo.';

  @override
  String get commonCheckConnection =>
      'Comprueba tu conexión e inténtalo de nuevo.';

  @override
  String get commonClearSearch => 'Borrar búsqueda';

  @override
  String commonMember(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count miembros',
      one: '$count miembro',
    );
    return '$_temp0';
  }

  @override
  String commonItemCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artículos',
      one: '$count artículo',
    );
    return '$_temp0';
  }

  @override
  String get integrationsTitle => 'Integraciones';

  @override
  String get homeAssistantTitle => 'Home Assistant';

  @override
  String get homeAssistantDescription =>
      'Conecta tu hogar con paneles, control por voz y automatizaciones.';

  @override
  String get homeAssistantConnections => 'Conexiones';

  @override
  String get homeAssistantNoConnections =>
      'Aún no hay conexiones de Home Assistant.';

  @override
  String get homeAssistantCreateConnection => 'Crear conexión';

  @override
  String get homeAssistantConnectionName => 'Nombre de la conexión';

  @override
  String get homeAssistantConnectionNameHint => 'Home Assistant';

  @override
  String get homeAssistantHouseholds => 'Hogares';

  @override
  String get homeAssistantPermissions => 'Permisos';

  @override
  String get homeAssistantWriteAccess =>
      'Permitir que Home Assistant haga cambios';

  @override
  String get homeAssistantFinanceAccess => 'Incluir datos financieros';

  @override
  String get homeAssistantTokenTitle => 'Token de conexión';

  @override
  String get homeAssistantTokenBody =>
      'Copia este token en Home Assistant ahora. Por seguridad, mitlist no puede mostrarlo de nuevo.';

  @override
  String get homeAssistantTokenCopied => 'Token de conexión copiado';

  @override
  String get homeAssistantRevoke => 'Revocar conexión';

  @override
  String get homeAssistantRevokeConfirm =>
      'Esto desconecta Home Assistant de inmediato. Puedes crear una nueva conexión más adelante.';

  @override
  String get homeAssistantRevoked => 'Revocada';

  @override
  String get homeAssistantNeverUsed => 'Sin usar';

  @override
  String homeAssistantLastUsed(String date) {
    return 'Último uso: $date';
  }

  @override
  String get homeAssistantSelectHousehold => 'Selecciona al menos un hogar.';

  @override
  String get homeAssistantRevokedSuccess =>
      'Conexión de Home Assistant revocada';

  @override
  String get homeAssistantLoadFailed =>
      'No se pudieron cargar las conexiones de Home Assistant.';

  @override
  String get homeAssistantReadOnly => 'Solo lectura';

  @override
  String get homeAssistantReadWrite => 'Lectura y escritura';

  @override
  String get welcomeTagline => 'Lista para convivir.';

  @override
  String get welcomeSignIn => 'Iniciar sesión';

  @override
  String get welcomeGuestLoading => 'Preparando…';

  @override
  String get welcomeContinueAsGuest => 'Continuar como invitado';

  @override
  String get welcomeInviteHeadline => 'Te han invitado';

  @override
  String get welcomeInviteSubtitle =>
      'Únete al hogar para compartir listas, tareas y gastos.';

  @override
  String get welcomeGuestFootnote =>
      'Sin registro. Crea una cuenta más adelante para conservar tus datos.';

  @override
  String get hubAppBarTitle => 'Inicio';

  @override
  String get hubHouseholdsSheetTitle => 'Hogares';

  @override
  String hubSwitchToHousehold(String name) {
    return 'Cambiar a $name';
  }

  @override
  String get hubCreateHousehold => 'Crear hogar';

  @override
  String get hubJoinHousehold => 'Unirse a hogar';

  @override
  String get hubInviteToHousehold => 'Invitar al hogar';

  @override
  String get hubHouseholdSettings => 'Configuración del hogar';

  @override
  String get hubQuickAdd => 'Añadir rápido';

  @override
  String get hubLoadErrorTitle => 'No se pudo cargar tu hogar';

  @override
  String get hubCalendarTooltip => 'Calendario';

  @override
  String get myHouseholdsTitle => 'Mis hogares';

  @override
  String get groupsJoinWithCode => 'Unirse con código';

  @override
  String get groupsFailedLoad => 'No se pudieron cargar los hogares';

  @override
  String get groupsFailedMore => 'No se pudieron cargar más hogares';

  @override
  String get groupsEmptyTitle => 'Aún no hay hogares';

  @override
  String get groupsEmptyDesc => 'Crea uno para empezar a organizar tu hogar.';

  @override
  String get groupsCreateHousehold => 'Crear hogar';

  @override
  String get choreAppBarTitle => 'Tareas';

  @override
  String get choreManageZones => 'Gestionar zonas';

  @override
  String get choreAddChore => 'Añadir tarea';

  @override
  String get choreAddHouseholds => 'Hogares';

  @override
  String get choreNoHouseholdTitle => 'Aún no hay hogar';

  @override
  String get choreNoHouseholdDesc =>
      'Crea un hogar o únete a uno antes de añadir tareas.';

  @override
  String get choreGoToHouseholds => 'Ir a hogares';

  @override
  String get choreNoChoresTitle => 'Aún no hay tareas';

  @override
  String get choreNoChoresDesc =>
      'Lleva el control de las tareas que se repiten en casa. Asígnalas a quien quieras del hogar.';

  @override
  String get choreAddAChore => 'Añadir una tarea';

  @override
  String get choreSectionThisWeek => 'Esta semana';

  @override
  String get choreSectionLater => 'Más adelante';

  @override
  String choreDoneSnackbar(String choreTitle) {
    return 'Hecha: $choreTitle';
  }

  @override
  String get choreLedgerSomeone => 'Alguien';

  @override
  String choreMovedToTomorrowSnackbar(String choreTitle) {
    return '$choreTitle pasa a mañana';
  }

  @override
  String choreUndoneSnackbar(String choreTitle) {
    return '$choreTitle vuelve a estar pendiente';
  }

  @override
  String get choreWhoEveryone => 'Todos';

  @override
  String choreWhoAlways(String name) {
    return 'Siempre $name';
  }

  @override
  String choreWhoAmongSelected(int count) {
    return 'Rota entre las $count personas que elegiste.';
  }

  @override
  String get choreWhoOrderLabel => 'Orden';

  @override
  String get choreFailedComplete =>
      'No se pudo completar la tarea. Inténtalo de nuevo.';

  @override
  String get choreFailedUndo =>
      'No se pudo deshacer la tarea. Inténtalo de nuevo.';

  @override
  String get choreFailedUpdateSubtask =>
      'No se pudo actualizar la subtarea. Inténtalo de nuevo.';

  @override
  String get choreFailedAddSubtask =>
      'No se pudo añadir la subtarea. Inténtalo de nuevo.';

  @override
  String get choreCreateListFirst => 'Crea primero una lista de la compra.';

  @override
  String get choreFailedAddSupplies =>
      'No se pudieron añadir los productos. Inténtalo de nuevo.';

  @override
  String get choreFailedReschedule =>
      'No se pudo cambiar la fecha de la tarea. Inténtalo de nuevo.';

  @override
  String get choreStatusDone => 'Hecha';

  @override
  String get choreYourTurn => 'Te toca';

  @override
  String choreSomeonesTurn(String name) {
    return 'Le toca a $name';
  }

  @override
  String get choreRefreshFailed =>
      'No se pudo actualizar. Se muestran las tareas guardadas.';

  @override
  String choreSupplySingular(num count) {
    return '$count producto';
  }

  @override
  String choreSupplyPlural(num count) {
    return '$count productos';
  }

  @override
  String get choreFrequencyHourly => 'Cada hora';

  @override
  String get choreFrequencyDaily => 'Diaria';

  @override
  String get choreFrequencyWeekly => 'Semanal';

  @override
  String get choreFrequencyMonthly => 'Mensual';

  @override
  String get choreFrequencyYearly => 'Anual';

  @override
  String get choreFrequencyAsNeeded => 'Según necesidad';

  @override
  String get choreFrequencyOneOff => 'Una sola vez';

  @override
  String choreEveryHours(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cada $countString horas',
      one: 'Cada hora',
    );
    return '$_temp0';
  }

  @override
  String choreEveryDays(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cada $countString días',
      one: 'Cada día',
    );
    return '$_temp0';
  }

  @override
  String choreEveryWeeks(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cada $countString semanas',
      one: 'Cada semana',
    );
    return '$_temp0';
  }

  @override
  String choreEveryMonths(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cada $countString meses',
      one: 'Cada mes',
    );
    return '$_temp0';
  }

  @override
  String choreEveryYears(num count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cada $countString años',
      one: 'Cada año',
    );
    return '$_temp0';
  }

  @override
  String choreMarkDone(String title) {
    return 'Marcar $title como hecha';
  }

  @override
  String get choreCreationTitle => 'Añadir tarea';

  @override
  String get choreEditTitle => 'Editar tarea';

  @override
  String get choreEditSaved => 'Tarea actualizada';

  @override
  String get choreCreationNameHint => 'Nombre de la tarea';

  @override
  String get choreCreationZoneLabel => 'Zona';

  @override
  String get choreCreationZoneManageHint =>
      'Mantén pulsada una zona para quitarla';

  @override
  String get choreCreationRemoveZoneTitle => '¿Quitar zona?';

  @override
  String choreCreationRemoveZoneBody(String zone) {
    return '$zone ya no aparecerá al añadir una tarea. Las tareas que ya la usan la conservan.';
  }

  @override
  String get choreCreationMoreOptions => 'Más opciones';

  @override
  String get choreCreationAssignLabel => 'Quién';

  @override
  String get choreCreationAssignTakeTurns => 'Por turnos';

  @override
  String get choreCreationAssignLeastDone => 'Quien menos ha hecho';

  @override
  String get choreCreationAssignAlphabetical => 'Alfabético';

  @override
  String get choreCreationAssignRandom => 'Al azar';

  @override
  String get choreCreationAssignHintTurns =>
      'Cada vez le toca a la siguiente persona.';

  @override
  String get choreCreationAssignHintAlpha =>
      'Va en orden alfabético de nombres.';

  @override
  String get choreCreationAssignHintLeast => 'Va a quien menos la ha hecho.';

  @override
  String get choreCreationAssignHintRandom =>
      'Elige a alguien al azar cada vez.';

  @override
  String get choreCreationLogWhenDone => 'Anotar cuándo se hace, sin tachar';

  @override
  String get choreCreationLogWhenDoneHelper =>
      'Registra la fecha sin marcarla como completada. Ideal para tareas de las que quieras un historial.';

  @override
  String get choreCreationRollOver => 'Aplazar si no se hace';

  @override
  String get choreCreationRollOverHelper =>
      'Si nadie la hace, pasa a la siguiente vez en lugar de quedarse esperando.';

  @override
  String get choreCreationNotesHint =>
      'Notas (opcional): pasos, recordatorios, lo que sea útil';

  @override
  String get choreCreationChoreAdded => 'Tarea añadida';

  @override
  String get choreCreationJoinFirst => 'Primero crea un hogar o únete a uno.';

  @override
  String get choreDayMon => 'Lun';

  @override
  String get choreDayTue => 'Mar';

  @override
  String get choreDayWed => 'Mié';

  @override
  String get choreDayThu => 'Jue';

  @override
  String get choreDayFri => 'Vie';

  @override
  String get choreDaySat => 'Sáb';

  @override
  String get choreDaySun => 'Dom';

  @override
  String get choreDetailSubtasks => 'Subtareas';

  @override
  String get choreDetailNewSubtask => 'Nueva subtarea';

  @override
  String get choreDetailSupplies => 'Productos';

  @override
  String get choreDetailMarkDone => 'Marcar como hecha';

  @override
  String get choreDetailUndoLast => 'Deshacer el último turno';

  @override
  String get choreDetailDeleteTitleDialog => 'Eliminar tarea';

  @override
  String get choreDetailDeleteBody =>
      'Esta tarea y su historial se eliminarán para siempre.';

  @override
  String get choreDetailDeleteSubtask => 'Eliminar subtarea';

  @override
  String get choreDetailSubtaskMarkNotDone => 'Marcar subtarea como no hecha';

  @override
  String get choreDetailSubtaskMarkDone => 'Marcar subtarea como hecha';

  @override
  String get recipeAppBarTitle => 'Cocina';

  @override
  String get recipeSearchHint => 'Receta, etiqueta, ingrediente';

  @override
  String get recipeSortLabel => 'Ordenar recetas';

  @override
  String get recipeSortNewest => 'Más recientes';

  @override
  String get recipeSortOldest => 'Más antiguas';

  @override
  String get recipeSortAZ => 'A-Z';

  @override
  String get recipeSortMostCooked => 'Las más cocinadas';

  @override
  String get recipeFavourite => 'Favorita';

  @override
  String recipeCookedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cocinado $count veces',
      one: 'Cocinado una vez',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedLast(String when) {
    return 'la última vez $when';
  }

  @override
  String recipeCookedDaysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'hace $days días',
      one: 'ayer',
      zero: 'hoy',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedWeeksAgo(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'hace $weeks semanas',
      one: 'hace una semana',
    );
    return '$_temp0';
  }

  @override
  String recipeCookedMonthsAgo(int months) {
    String _temp0 = intl.Intl.pluralLogic(
      months,
      locale: localeName,
      other: 'hace $months meses',
      one: 'hace un mes',
    );
    return '$_temp0';
  }

  @override
  String get recipeAddRecipe => 'Añadir receta';

  @override
  String get recipeFailedLoad => 'Tu cocina no se ha cargado';

  @override
  String get recipeFailedMore => 'El resto de tus recetas no se ha cargado';

  @override
  String get recipeBuildKitchen => 'Monta tu cocina';

  @override
  String get recipeBuildKitchenDesc =>
      'Importa recetas, agrúpalas en recetarios, planifica las comidas y convierte la semana en una lista de la compra.';

  @override
  String get recipeNoMatchTitle => 'Ninguna receta coincide';

  @override
  String get recipeNoMatchDesc => 'Prueba otra búsqueda o filtro.';

  @override
  String get recipeShowAllRecipes => 'Mostrar todas las recetas';

  @override
  String recipeCountLabel(num visible, num total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total recetas',
      one: '$total receta',
    );
    return '$visible de $_temp0';
  }

  @override
  String get recipeFilterAll => 'Todas';

  @override
  String get recipeFilterShared => 'Compartidas';

  @override
  String get recipeFilterPrivate => 'Privadas';

  @override
  String recipeImageSemantics(String title) {
    return 'Imagen de $title';
  }

  @override
  String recipeMinLabel(num minutes) {
    return '$minutes min';
  }

  @override
  String recipeServesLabel(num servings) {
    return 'Para $servings';
  }

  @override
  String get recipeAddToList => 'Añadir a la lista';

  @override
  String get recipeAddOnlyMissing => 'Añadir solo lo que falta';

  @override
  String recipeAddMissingAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Se añadieron $count artículos que faltaban',
      one: 'Se añadió $count artículo que faltaba',
      zero: 'No falta nada, ya lo tienes todo',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksTitle => 'Recetarios';

  @override
  String get cookbooksEmptyTitle => 'Aún no hay recetarios';

  @override
  String get cookbooksEmptyDesc =>
      'Agrupa tus recetas en recetarios para encontrarlas más rápido.';

  @override
  String get cookbooksAdd => 'Nuevo recetario';

  @override
  String get cookbooksSheetTitle => 'Nuevo recetario';

  @override
  String get cookbooksFieldName => 'Nombre';

  @override
  String get cookbooksValidationName => 'Introduce un nombre de recetario';

  @override
  String get cookbooksCouldNotCreate => 'No se pudo crear el recetario';

  @override
  String get cookbooksCouldNotRename => 'No se pudo renombrar el recetario';

  @override
  String get cookbooksCouldNotDelete => 'No se pudo eliminar el recetario';

  @override
  String get cookbooksDeleteTitle => '¿Eliminar recetario?';

  @override
  String get cookbooksDeleteBody =>
      'Esto elimina el recetario. Tus recetas siguen en tu cocina.';

  @override
  String cookbooksRecipeCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recetas',
      one: '$count receta',
      zero: 'Sin recetas',
    );
    return '$_temp0';
  }

  @override
  String get cookbooksNoHouseholdDesc =>
      'Únete a un hogar o crea uno para crear recetarios.';

  @override
  String get cookbookDetailEmptyTitle => 'Aún no hay recetas aquí';

  @override
  String get cookbookDetailEmptyDesc =>
      'Añade recetas a este recetario para verlas aquí.';

  @override
  String get cookbookDetailAddRecipes => 'Añadir recetas';

  @override
  String get cookbookAddRecipesSheetTitle => 'Añadir recetas';

  @override
  String get cookbookRemoveRecipe => 'Quitar del recetario';

  @override
  String get cookbookRecipeRemoved => 'Quitada del recetario';

  @override
  String cookbookRecipesAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recetas añadidas',
      one: '$count receta añadida',
    );
    return '$_temp0';
  }

  @override
  String recipeRatingLabel(String rating, num count) {
    return '$rating ($count)';
  }

  @override
  String get recipeCreationTitle => 'Nueva receta';

  @override
  String get recipeCreationStartHeadline => 'Empieza tu receta';

  @override
  String get recipeCreationMoreDetails => 'Más detalles';

  @override
  String get recipeCreationImportURL => 'Pegar un enlace o una receta';

  @override
  String get recipeCreationImportURLDesc =>
      'Pega un enlace, la descripción de un vídeo o una receta que te enviaron';

  @override
  String get recipeCreationTypeItIn => 'Escribirla';

  @override
  String get recipeCreationTypeItInDesc =>
      'Empieza con un título y añade ingredientes después';

  @override
  String get recipeCreationFromPhoto => 'Leer una foto';

  @override
  String get recipeCreationFromPhotoDesc =>
      'Haz una foto de una ficha o página de recetas. El texto se lee en este dispositivo y no se envía a ninguna parte';

  @override
  String get recipePhotoTitle => 'Fotografía la receta';

  @override
  String get recipePhotoReading => 'Leyendo la receta…';

  @override
  String get recipePhotoNothingFound =>
      'No se encontró ninguna receta en la foto. Prueba más cerca y de frente.';

  @override
  String recipePhotoRead(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients ingredientes',
      one: '$ingredients ingrediente',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps pasos',
      one: '$steps paso',
    );
    return 'Se leyeron $_temp0 y $_temp1. Revísalos antes de guardar.';
  }

  @override
  String get receiptScanTitle => 'Haz una foto del tique';

  @override
  String get receiptScanReading => 'Leyendo el tique…';

  @override
  String get receiptScanNoTotal =>
      'No se encontró el total en el tique. Introduce el importe a mano.';

  @override
  String get receiptScanCheckTotal =>
      'Las líneas del tique no suman su total. Revisa el importe y las notas.';

  @override
  String get receiptRememberPurchases => 'Recordar lo comprado';

  @override
  String receiptRememberPurchasesDesc(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artículos habituales',
      one: '$count artículo habitual',
    );
    return 'Contar $_temp0 como comprados, para reponer y sugerencias';
  }

  @override
  String receiptTickListItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artículos',
      one: '$count artículo',
    );
    return 'Marcar $_temp0 en tus listas';
  }

  @override
  String get recipeCreationURLInput => 'Enlace o texto de la receta';

  @override
  String get recipeCreationURLHint =>
      'Pega un enlace, la descripción de un vídeo o una receta entera';

  @override
  String get recipeCreationFetching => 'Cargando…';

  @override
  String get recipeCreationFetchDetails => 'Cargar datos';

  @override
  String get recipeCreationChooseImage => 'Elegir una imagen';

  @override
  String recipeCreationSelectImage(num index) {
    return 'Seleccionar imagen $index';
  }

  @override
  String get recipeCreationTitleInput => 'Título de la receta';

  @override
  String get recipeCreationTitleHint => 'Tortitas del domingo';

  @override
  String get recipeCreationDiscardTitle => '¿Descartar receta?';

  @override
  String get recipeCreationDiscardBody =>
      'Tienes contenido sin guardar en esta receta.';

  @override
  String get recipeCreationKeepEditing => 'Seguir editando';

  @override
  String get recipeCreationDiscard => 'Descartar';

  @override
  String recipeListItemNote(String title) {
    return 'De la receta: $title';
  }

  @override
  String recipeCreationImportedCounts(int ingredients, int steps) {
    String _temp0 = intl.Intl.pluralLogic(
      ingredients,
      locale: localeName,
      other: '$ingredients ingredientes',
      one: '$ingredients ingrediente',
      zero: 'ningún ingrediente',
    );
    String _temp1 = intl.Intl.pluralLogic(
      steps,
      locale: localeName,
      other: '$steps pasos',
      one: '$steps paso',
      zero: 'ningún paso',
    );
    return 'Importado: $_temp0 y $_temp1';
  }

  @override
  String get recipeImportWhenOnline => 'Importar al conectar';

  @override
  String recipeImportQueued(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count enlaces guardados. Las recetas se importarán cuando tengas conexión.',
      one: 'Enlace guardado. La receta se importará cuando tengas conexión.',
    );
    return '$_temp0';
  }

  @override
  String recipeImportQueueImported(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recetas importadas de enlaces guardados.',
      one: '$count receta importada de un enlace guardado.',
    );
    return '$_temp0';
  }

  @override
  String recipeImportQueueSavedAsLinks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'No se pudieron leer $count páginas, así que se guardaron como enlaces.',
      one: 'No se pudo leer $count página, así que se guardó como enlace.',
    );
    return '$_temp0';
  }

  @override
  String get recipeCreationCouldNotFetch =>
      'No se pudieron obtener los detalles de ese enlace.';

  @override
  String get recipeImportVideoNoRecipe =>
      'Este vídeo no tiene la receta escrita. Copia su descripción y pégala aquí.';

  @override
  String get recipeImportPasteCaption => 'Pegar descripción';

  @override
  String get recipeImportCopyCaptionFirst =>
      'Aún no hay nada que pegar. Copia primero la descripción del vídeo.';

  @override
  String get recipeImportTextNoRecipe =>
      'No se encontró ninguna receta en ese texto.';

  @override
  String get recipeImportTextUnsupported =>
      'Este servidor aún no puede leer recetas pegadas. Pega un enlace o escribe la receta.';

  @override
  String get recipeImportTextReadOnDevice =>
      'Este servidor aún no puede leer recetas pegadas, así que la app la leyó. Revisa lo que encontró.';

  @override
  String get recipeImportTextReadOffline =>
      'Estás sin conexión, así que la app la leyó. Revisa lo que encontró.';

  @override
  String recipeImportQueueVideos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count vídeos no tienen la receta escrita, así que se guardaron con sus enlaces.',
      one:
          '$count vídeo no tiene la receta escrita, así que se guardó con su enlace.',
    );
    return '$_temp0';
  }

  @override
  String get recipeCreationCreated => 'Receta creada';

  @override
  String get recipeCreationCouldNotCreate => 'No se pudo crear la receta.';

  @override
  String get recipeCreationImportedTitle => 'Receta importada';

  @override
  String recipeCreationFromHost(String host) {
    return 'Receta de $host';
  }

  @override
  String get recipeCreationNotesInput => 'Notas';

  @override
  String get recipeCreationNotesHint =>
      'Qué hace que valga la pena guardar esta receta';

  @override
  String get recipeCreationPrepLabel => 'Preparación (min)';

  @override
  String get recipeCreationCookLabel => 'Cocción (min)';

  @override
  String get recipeCreationServingsLabel => 'Raciones';

  @override
  String get recipeCreationTagsInput => 'Etiquetas';

  @override
  String get recipeCreationTagsHint => 'rápido, vegetariano';

  @override
  String get recipeCreationSaveForHousehold => 'Guardar para el hogar';

  @override
  String get recipeCreationSaveForHouseholdPrivate =>
      'Mantenla privada por ahora. Puedes compartirla más tarde.';

  @override
  String get recipeCreationIngredients => 'Ingredientes';

  @override
  String get recipeCreationIngredientsHelper =>
      'Añade un ingrediente por línea.';

  @override
  String get recipeCreationAddIngredient => 'Añadir ingrediente';

  @override
  String get recipeCreationIngredientHint => '200 g de harina';

  @override
  String get recipeCreationSteps => 'Pasos';

  @override
  String get recipeCreationStepsHelper =>
      'Mantén cada paso lo bastante corto para seguirlo mientras cocinas.';

  @override
  String get recipeCreationAddStep => 'Añadir paso';

  @override
  String get recipeCreationStepHint => 'Mezclar la masa';

  @override
  String get recipeCreationNutritionInput => 'Información nutricional';

  @override
  String get recipeCreationNutritionHint =>
      '520 kcal, 24 g de proteína, rica en fibra';

  @override
  String get recipeCreationCreating => 'Creando…';

  @override
  String get recipeCreationCreateRecipe => 'Crear receta';

  @override
  String get recipeDetailEdit => 'Editar';

  @override
  String get recipeEditTitle => 'Editar receta';

  @override
  String get recipeEditSaved => 'Receta guardada';

  @override
  String get recipeEditCouldNotSave => 'No se pudo guardar la receta.';

  @override
  String get recipeEditContentNeedsServerUpdate =>
      'Los ingredientes y los pasos se podrán cambiar cuando este servidor se actualice.';

  @override
  String recipeCreationRemoveIngredient(int index) {
    return 'Quitar el ingrediente $index';
  }

  @override
  String recipeCreationRemoveStep(int index) {
    return 'Quitar el paso $index';
  }

  @override
  String get recipeDetailTitle => 'Receta';

  @override
  String get recipeDetailDeleteTooltip => 'Eliminar receta';

  @override
  String get recipeDetailAddToList => 'Añadir a la lista';

  @override
  String get recipeDetailCook => 'Cocinar';

  @override
  String get recipeDetailGone => 'Esta receta ya no existe';

  @override
  String get recipeDetailGoneDesc => 'Se eliminó o no está compartida contigo.';

  @override
  String get pageNotFoundTitle => 'Esta página no existe';

  @override
  String get pageNotFoundDesc =>
      'Puede que el enlace sea antiguo o esté mal escrito.';

  @override
  String get recipeDetailCouldNotLoad => 'Esta receta no se ha cargado';

  @override
  String get recipeDetailDeleteTitle => 'Eliminar receta';

  @override
  String get recipeDetailDeleteBody =>
      'Esta receta se eliminará para siempre. No se puede deshacer.';

  @override
  String get recipeDetailSharedLabel => 'Compartida';

  @override
  String get recipeDetailPrivateLabel => 'Solo tú';

  @override
  String recipeDetailBy(String author) {
    return 'Por $author';
  }

  @override
  String get recipeDetailTotal => 'Total';

  @override
  String get recipeDetailPrep => 'Preparación';

  @override
  String get recipeDetailServings => 'Raciones';

  @override
  String get recipeDetailUpdated => 'Actualizada';

  @override
  String get recipeDetailNutrition => 'Información nutricional';

  @override
  String get recipeNutritionPerServing => 'Información nutricional por ración';

  @override
  String recipeNutritionPerServingSize(String size) {
    return 'Información nutricional por ración ($size)';
  }

  @override
  String recipeNutritionPer(String size) {
    return 'Información nutricional por $size';
  }

  @override
  String recipeNutritionProtein(String amount) {
    return '$amount de proteínas';
  }

  @override
  String recipeNutritionCarbs(String amount) {
    return '$amount de carbohidratos';
  }

  @override
  String recipeNutritionFat(String amount) {
    return '$amount de grasas';
  }

  @override
  String recipeNutritionSaturated(String amount) {
    return '$amount de grasas saturadas';
  }

  @override
  String recipeNutritionSugar(String amount) {
    return '$amount de azúcares';
  }

  @override
  String recipeNutritionFiber(String amount) {
    return '$amount de fibra';
  }

  @override
  String recipeNutritionSodium(String amount) {
    return '$amount de sodio';
  }

  @override
  String recipeNutritionCholesterol(String amount) {
    return '$amount de colesterol';
  }

  @override
  String get recipeDetailEquipment => 'Equipamiento';

  @override
  String get recipeDetailIngredients => 'Ingredientes';

  @override
  String get recipeDetailSteps => 'Pasos';

  @override
  String get recipeDetailWatchVideo => 'Ver vídeo';

  @override
  String get recipeDetailWatchVideoSemantics => 'Ver vídeo de la receta';

  @override
  String get recipeDetailViewOriginal => 'Ver receta original';

  @override
  String get recipeDetailViewOriginalSemantics =>
      'Ver receta original en el navegador';

  @override
  String get cookModeCouldNotLoad => 'Esta receta no se ha cargado';

  @override
  String get cookModeClose => 'Cerrar';

  @override
  String get cookModeDecreaseServings => 'Reducir raciones';

  @override
  String get cookModeIncreaseServings => 'Aumentar raciones';

  @override
  String get cookModeStartCooking => 'Empezar a cocinar';

  @override
  String get cookModeGathered => 'preparado';

  @override
  String get cookModeNotGathered => 'sin preparar';

  @override
  String cookModeStepOf(num step, num total) {
    return 'Paso $step de $total';
  }

  @override
  String get cookModeExitTooltip => 'Salir del modo cocina';

  @override
  String get cookModeLeaveTitle => '¿Dejar de cocinar?';

  @override
  String get cookModeLeaveBody => 'Tus temporizadores en marcha se detendrán.';

  @override
  String get cookModeLeaveConfirm => 'Dejar de cocinar';

  @override
  String get cookModeKeepCooking => 'Seguir cocinando';

  @override
  String get cookModeTimerDone => 'Temporizador terminado';

  @override
  String get cookModeDoneArrow => 'Siguiente paso';

  @override
  String get cookModeFinish => 'Terminar';

  @override
  String cookModeStepLabel(num number) {
    return 'Paso $number';
  }

  @override
  String cookModeStepDone(num number) {
    return 'Paso $number hecho. Toca para volver';
  }

  @override
  String cookModeCurrentStep(num number) {
    return 'Paso actual: $number';
  }

  @override
  String cookModeStepJump(num number, String description) {
    return 'Paso $number: $description. Toca para saltar a este paso';
  }

  @override
  String cookModeBackToStep(num step) {
    return 'Volver al paso $step';
  }

  @override
  String get cookModeShowIngredients => 'Mostrar ingredientes';

  @override
  String get cookModeIngredients => 'Ingredientes';

  @override
  String get cookModeFinished => 'Terminado. Buen provecho.';

  @override
  String get cookModeRecordedCooked => 'Anotado como cocinado';

  @override
  String get cookModeCouldNotRecord => 'No se pudo anotar que lo cocinaste.';

  @override
  String get cookModeFinishCooking => 'Terminar de cocinar';

  @override
  String get cookModeAdvanceStep => 'Hecho, avanzar al siguiente paso';

  @override
  String get expenseAppBarTitle => 'Dinero';

  @override
  String get expenseScanReceiptTooltip => 'Escanear tique';

  @override
  String get expenseAddExpense => 'Añadir gasto';

  @override
  String get expenseSettleUp => 'Saldar';

  @override
  String get expenseYouAreOwed => 'Te deben';

  @override
  String get expenseYouOwe => 'Debes';

  @override
  String get expenseAllSquare => 'Estás en paz';

  @override
  String expenseSuggestedPayments(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pagos sugeridos',
      one: '$count pago sugerido',
    );
    return '$_temp0 para saldar cuentas';
  }

  @override
  String expenseOpenBalances(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count saldos pendientes',
      one: '$count saldo pendiente',
    );
    return '$_temp0 en el hogar';
  }

  @override
  String get expenseBalanceUncountedTitle => 'Tu saldo';

  @override
  String get expenseBalanceUncounted =>
      'Tus últimos cambios contarán cuando se sincronicen';

  @override
  String get expenseNoOneOwes => 'Nadie necesita pagar a nadie ahora mismo';

  @override
  String get expenseTabTimeline => 'Historial';

  @override
  String get expenseTabSettlements => 'Pagos';

  @override
  String get expenseToday => 'Hoy';

  @override
  String get expenseYesterday => 'Ayer';

  @override
  String get expenseNoExpensesTitle => 'Aún no hay gastos';

  @override
  String get expenseNoExpensesDesc =>
      'Lleva las cuentas de los gastos compartidos del hogar.';

  @override
  String get expenseAddFirstExpense => 'Añadir primer gasto';

  @override
  String get expenseLoadError =>
      'No se pudieron cargar los gastos. Comprueba tu conexión.';

  @override
  String get expenseLoadMoreError => 'No se pudieron cargar más gastos.';

  @override
  String expensePaidBy(String payer) {
    return 'Pagado por $payer';
  }

  @override
  String expenseConvertedAmount(String amount) {
    return '≈ $amount';
  }

  @override
  String get expenseDeleteTitle => 'Eliminar gasto';

  @override
  String get expenseDeleteBody =>
      'Este gasto y todos sus tiques se eliminarán para siempre. No se puede deshacer.';

  @override
  String get expenseSettlementRecorded =>
      'Pago registrado. Pendiente de confirmación';

  @override
  String get expenseSettlementFailed => 'No se pudo registrar el pago.';

  @override
  String get expenseSettlementNeedsYou => 'Necesita tu confirmación';

  @override
  String get expenseSettlementWaiting => 'Esperando confirmación';

  @override
  String get expenseSettlementHistory => 'Pagos recientes';

  @override
  String expenseSettlementRow(String from, String to) {
    return '$from pagó a $to';
  }

  @override
  String get expenseSettlementConfirmAction => 'Confirmar';

  @override
  String get expenseSettlementDeclineAction => 'Rechazar';

  @override
  String get expenseSettlementCancelAction => 'Cancelar solicitud';

  @override
  String get expenseSettlementStatusConfirmed => 'Confirmado';

  @override
  String get expenseSettlementStatusDeclined => 'Rechazado';

  @override
  String get expenseSettlementResponseFailed =>
      'No se pudo actualizar el pago.';

  @override
  String get expenseSettlementCancelFailed => 'No se pudo cancelar el pago.';

  @override
  String get expenseSuggestedPaymentsTitle => 'Pagos sugeridos';

  @override
  String get expenseSuggestedPaymentsDesc =>
      'El menor número de pagos para saldar todas las cuentas. Registra cada uno cuando esté hecho.';

  @override
  String get expenseAllSettled => 'Todo saldado';

  @override
  String get expenseNoOneOwesRight => 'Nadie debe nada a nadie ahora mismo.';

  @override
  String get expenseRecordHelper => 'Registra este pago cuando ya esté hecho.';

  @override
  String get expenseRecordSettlement => 'Registrar pago';

  @override
  String get expenseBalances => 'Saldos';

  @override
  String expenseBalancesOpen(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pendientes',
      one: '$count pendiente',
    );
    return '$_temp0';
  }

  @override
  String get expenseNoBalances =>
      'Aún no hay saldos. Añade un gasto repartido para empezar las cuentas.';

  @override
  String get expenseIsOwed => 'le deben';

  @override
  String get expenseOwes => 'debe';

  @override
  String get expenseSettled => 'saldado';

  @override
  String get recurringAppBarTitle => 'Recurrentes';

  @override
  String get recurringAddRecurring => 'Añadir recurrente';

  @override
  String get recurringAddRecurringTooltip => 'Añadir gasto recurrente';

  @override
  String get recurringNoRecurringTitle => 'No hay gastos recurrentes';

  @override
  String get recurringNoRecurringDesc =>
      'Alquiler, suscripciones, la factura de internet: añádelos una vez y aparecerán en el historial cuando toque.';

  @override
  String get recurringPauseTooltip => 'Pausar';

  @override
  String get recurringResumeTooltip => 'Reanudar';

  @override
  String get recurringDeleteTooltip => 'Eliminar';

  @override
  String recurringNextDate(String date) {
    return 'Próximo: $date';
  }

  @override
  String get recurringDeleteTitle => 'Eliminar gasto recurrente';

  @override
  String get recurringDeleteBody => 'Dejarán de crearse los próximos gastos.';

  @override
  String get recurringFrequencyDaily => 'Diario';

  @override
  String get recurringFrequencyWeekly => 'Semanal';

  @override
  String get recurringFrequencyBiweekly => 'Cada 2 semanas';

  @override
  String get recurringFrequencyMonthly => 'Mensual';

  @override
  String get recurringFrequencyQuarterly => 'Trimestral';

  @override
  String get recurringFrequencyYearly => 'Anual';

  @override
  String get recurringNoHouseholdDesc =>
      'Únete a un hogar o crea uno para gestionar los gastos recurrentes';

  @override
  String get listAppBarTitle => 'Listas';

  @override
  String get listShoppingTripTooltip => 'Ir a comprar';

  @override
  String get listSearchLabel => 'Buscar listas';

  @override
  String get listSearchHint => 'Nombre, p. ej. supermercado';

  @override
  String get listScanTooltip => 'Escanear tique o lista';

  @override
  String get listSortLabel => 'Ordenar';

  @override
  String get listSortNewest => 'Más recientes';

  @override
  String get listSortOldest => 'Más antiguas';

  @override
  String get listSortAZ => 'A–Z';

  @override
  String get listSortMostItems => 'Más artículos';

  @override
  String get listSortGridView => 'Vista de cuadrícula';

  @override
  String get listNewList => 'Nueva lista';

  @override
  String get listFilterAll => 'Todas';

  @override
  String get listFilterShopping => 'Compra';

  @override
  String get listFilterTodo => 'Tareas';

  @override
  String get listFilterCustom => 'Personalizadas';

  @override
  String get listEmptyShopping => 'No hay listas de la compra';

  @override
  String get listEmptyTodo => 'No hay listas de tareas';

  @override
  String get listEmptyCustom => 'No hay listas personalizadas';

  @override
  String get listEmptyAll => 'Aún no hay listas';

  @override
  String get listEmptyShoppingDesc =>
      'Para la compra, preparar comidas o los recados del fin de semana.';

  @override
  String get listEmptyTodoDesc =>
      'Tareas, quehaceres, cualquier cosa con una casilla.';

  @override
  String get listEmptyCustomDesc => 'A tu manera: tu lista, tus reglas.';

  @override
  String get listEmptyAllDesc =>
      'Un solo sitio para la compra y las tareas, donde todos en casa pueden añadir y tachar.';

  @override
  String get listCreateShopping => 'Crear una lista de la compra';

  @override
  String get listCreateTodo => 'Crear una lista de tareas';

  @override
  String get listCreateCustom => 'Crear una lista personalizada';

  @override
  String get listCreateFirst => 'Crear tu primera lista';

  @override
  String get listStartShopping => 'Empezar una lista de la compra';

  @override
  String get listNewShoppingName => 'Lista de la compra';

  @override
  String listNoMatch(String query) {
    return 'Ninguna lista coincide con «$query»';
  }

  @override
  String get listSearchDesc =>
      'Se busca en los nombres y en los artículos de las listas.';

  @override
  String get listRenameTitle => 'Renombrar lista';

  @override
  String get listCouldNotRename => 'No se pudo renombrar la lista.';

  @override
  String get listDeleteTitle => 'Eliminar lista';

  @override
  String get listDeleteBody =>
      'Esta lista y todos sus artículos se eliminarán para siempre.';

  @override
  String get listCouldNotDelete => 'No se pudo eliminar la lista.';

  @override
  String get listQuickAddItemTooltip => 'Añadir artículo rápido';

  @override
  String listQuickAddItemSemantics(String name) {
    return 'Añadir artículo rápido a $name';
  }

  @override
  String get listOptionsTooltip => 'Opciones de lista';

  @override
  String listSharedWith(String name) {
    return 'Compartida con $name';
  }

  @override
  String listDetailEditName(String name) {
    return 'Editar nombre de lista, $name';
  }

  @override
  String get listDetailAllCheckedOff => 'Todo hecho';

  @override
  String get listDetailClearChecked => 'Quitar marcados';

  @override
  String get listDetailCheckedOff => 'Marcados';

  @override
  String get listDetailGone => 'Esta lista ya no existe';

  @override
  String get listDetailGoneDesc => 'Se eliminó o no está compartida contigo.';

  @override
  String get listDetailCouldNotLoad => 'Esta lista no se ha cargado';

  @override
  String get listDetailCouldNotUpdate =>
      'No se pudo actualizar. Inténtalo de nuevo.';

  @override
  String get listDetailCouldNotAddItem =>
      'No se pudo añadir el artículo. Inténtalo de nuevo.';

  @override
  String get listDetailCouldNotClear =>
      'No se pudieron quitar los artículos. Inténtalo de nuevo.';

  @override
  String get listDetailCouldNotReorder =>
      'No se pudieron reordenar los artículos. Inténtalo de nuevo.';

  @override
  String listDetailItemsAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artículos añadidos a la lista',
      one: '$count artículo añadido a la lista',
    );
    return '$_temp0';
  }

  @override
  String get listDetailCouldNotStartScan =>
      'No se pudo iniciar el escaneo. Inténtalo de nuevo.';

  @override
  String get listDetailPriceInput => 'Precio';

  @override
  String get listDetailPriceHint => '0,00';

  @override
  String get listDetailCouldNotSetPrice => 'No se pudo guardar el precio.';

  @override
  String get listDetailClearTitle => 'Vaciar lista';

  @override
  String listDetailClearBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'los $count artículos',
      one: 'el artículo',
    );
    return 'Esto eliminará $_temp0. Puedes deshacerlo con la flecha de deshacer hasta que salgas de la lista.';
  }

  @override
  String get listDetailClearConfirm => 'Vaciar lista';

  @override
  String get listDetailArchiveTitle => 'Archivar lista';

  @override
  String get listDetailArchiveBody => 'Esta lista se ocultará de tu hogar.';

  @override
  String get listDetailFailedArchive => 'No se pudo archivar la lista.';

  @override
  String get listDetailDeleteTitle => 'Eliminar lista';

  @override
  String get listDetailDeleteBody =>
      'Esta lista y todos sus artículos se eliminarán para siempre. No se puede deshacer.';

  @override
  String get listDetailCouldNotDelete => 'No se pudo eliminar la lista.';

  @override
  String get listDetailExpenseGenerated => 'Gasto generado';

  @override
  String listDetailExpenseAlreadyRecorded(String description) {
    return 'Ya registrado: $description';
  }

  @override
  String listDetailExpenseGeneratedNewOnly(String amount) {
    return '$amount añadidos: el resto ya está en un gasto';
  }

  @override
  String get listDetailCouldNotLoadCostSummary =>
      'No se pudo cargar el resumen de costes.';

  @override
  String get listDetailCouldNotAddPhoto => 'No se pudo añadir la foto.';

  @override
  String get listDetailCouldNotRemovePhoto => 'No se pudo eliminar la foto.';

  @override
  String get listDetailListImage => 'Imagen de la lista';

  @override
  String get listDetailCheckAll => 'Marcar todo';

  @override
  String get listDetailCostSummary => 'Resumen de costes';

  @override
  String get calendarAppBarTitle => 'Calendario';

  @override
  String get calendarViewWeek => 'Semana';

  @override
  String get calendarViewMonth => 'Mes';

  @override
  String get calendarViewAgenda => 'Agenda';

  @override
  String get calendarWeekView => 'Vista semanal';

  @override
  String get calendarMonthView => 'Vista mensual';

  @override
  String get calendarAgendaView => 'Vista de agenda';

  @override
  String get calendarPreviousWeek => 'Semana anterior';

  @override
  String get calendarNextWeek => 'Semana siguiente';

  @override
  String get calendarPreviousMonth => 'Mes anterior';

  @override
  String get calendarNextMonth => 'Mes siguiente';

  @override
  String get calendarMonthJanuary => 'Enero';

  @override
  String get calendarMonthFebruary => 'Febrero';

  @override
  String get calendarMonthMarch => 'Marzo';

  @override
  String get calendarMonthApril => 'Abril';

  @override
  String get calendarMonthMay => 'Mayo';

  @override
  String get calendarMonthJune => 'Junio';

  @override
  String get calendarMonthJuly => 'Julio';

  @override
  String get calendarMonthAugust => 'Agosto';

  @override
  String get calendarMonthSeptember => 'Septiembre';

  @override
  String get calendarMonthOctober => 'Octubre';

  @override
  String get calendarMonthNovember => 'Noviembre';

  @override
  String get calendarMonthDecember => 'Diciembre';

  @override
  String get calendarShortMon => 'Lun';

  @override
  String get calendarShortTue => 'Mar';

  @override
  String get calendarShortWed => 'Mié';

  @override
  String get calendarShortThu => 'Jue';

  @override
  String get calendarShortFri => 'Vie';

  @override
  String get calendarShortSat => 'Sáb';

  @override
  String get calendarShortSun => 'Dom';

  @override
  String get calendarToday => 'Hoy';

  @override
  String calendarDayLabel(num day) {
    return 'Día $day';
  }

  @override
  String calendarDayEvents(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count eventos',
      one: '$count evento',
    );
    return '$_temp0';
  }

  @override
  String get calendarDayMenuHint => 'Abre las opciones del día';

  @override
  String get calendarNothingPlanned => 'Nada previsto';

  @override
  String get calendarNothingAhead => 'Nada por delante';

  @override
  String get calendarNothingAheadDesc =>
      'Las próximas tareas, planes de comidas y gastos recurrentes aparecerán aquí.';

  @override
  String get calendarAddChore => 'Añadir tarea';

  @override
  String get calendarAddExpense => 'Añadir gasto';

  @override
  String get calendarViewInWeek => 'Ver en la semana';

  @override
  String get calendarEventMeal => 'Comida';

  @override
  String get mealPlanSuggested => 'Sugerencias';

  @override
  String get mealPlanAllRecipes => 'Todas las recetas';

  @override
  String mealSuggestionUsuallyEvery(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Suele ser cada $weeks semanas',
      one: 'Suele ser cada semana',
    );
    return '$_temp0';
  }

  @override
  String mealSuggestionNotHadInWeeks(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Sin comerlo desde hace $weeks semanas',
      one: 'Sin comerlo desde hace una semana',
    );
    return '$_temp0';
  }

  @override
  String get mealSuggestionNew => 'Nueva, aún sin planificar';

  @override
  String mealSuggestionFavourite(int count) {
    return 'Un favorito, planificado $count veces';
  }

  @override
  String mealSuggestionFavouriteCooked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Un favorito, cocinado $count veces',
      one: 'Un favorito, cocinado una vez',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanFillDinners => 'Completar las cenas libres';

  @override
  String mealPlanHomeCount(int home, int total) {
    return '$home de $total en casa';
  }

  @override
  String mealPlanHomeAway(num count, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$names no están',
      one: '$names no está',
    );
    return '$_temp0';
  }

  @override
  String mealPlanHomeNamesPair(String first, String second) {
    return '$first y $second';
  }

  @override
  String mealPlanOnlyHome(String name) {
    return 'Solo $name en casa';
  }

  @override
  String get mealPlanNobodyHome => 'Nadie en casa';

  @override
  String mealPlanMakeServings(int count) {
    return 'Cambiar a $count';
  }

  @override
  String mealPlanMakeServingsHint(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Planificar para las $count personas en casa',
      one: 'Planificar para la persona en casa',
    );
    return '$_temp0';
  }

  @override
  String mealPlanFilledDinners(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cenas planificadas',
      one: '1 cena planificada',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanNothingToFill =>
      'No quedan recetas que sugerir esta semana';

  @override
  String get mealEntryLeftovers => 'Sobras';

  @override
  String mealEntryLeftoversOf(String title) {
    return 'Sobras: $title';
  }

  @override
  String get mealEntryEatingOut => 'Comer fuera';

  @override
  String mealEntryCookedOn(String day) {
    return 'Cocinado el $day';
  }

  @override
  String get mealPlanChangeMeal => 'Cambiar comida';

  @override
  String get mealPlanAddNote => 'Añadir una nota';

  @override
  String get mealPlanEditNote => 'Editar nota';

  @override
  String get mealPlanNoteHint =>
      'Por ejemplo «en casa de Mira» o «noche de pizza»';

  @override
  String get mealPlanEntriesUnsupported =>
      'Este servidor aún no puede guardar sobras ni comidas fuera. Se queda en este dispositivo hasta que se actualice el servidor.';

  @override
  String get calendarPlanMeal => 'Planificar una comida';

  @override
  String get calendarEventChore => 'Tarea';

  @override
  String get calendarEventRecurring => 'Recurrente';

  @override
  String get calendarEventExpense => 'Gasto';

  @override
  String get calendarEventListReminder => 'Recordatorio de lista';

  @override
  String get calendarEventReminder => 'Recordatorio';

  @override
  String calendarServingsPpl(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: '$servings raciones',
      one: '$servings ración',
    );
    return '$_temp0';
  }

  @override
  String get calendarNoHouseholdDesc =>
      'Únete a un hogar o crea uno para ver el calendario';

  @override
  String get calendarCreateHousehold => 'Crear hogar';

  @override
  String calendarWeekHeader(String weekStart, String weekEnd) {
    return '$weekStart – $weekEnd';
  }

  @override
  String calendarMonthHeader(String month, num year) {
    return '$month $year';
  }

  @override
  String get mealPlanAppBarTitle => 'Plan de comidas';

  @override
  String get mealPlanPreviousWeek => 'Semana anterior';

  @override
  String get mealPlanNextWeek => 'Semana siguiente';

  @override
  String get mealPlanBreakfast => 'Desayuno';

  @override
  String get mealPlanLunch => 'Almuerzo';

  @override
  String get mealPlanDinner => 'Cena';

  @override
  String get mealPlanAddMeal => 'Añadir comida';

  @override
  String get mealPlanRecipeFallback => 'Receta';

  @override
  String mealPlanServings(num servings) {
    String _temp0 = intl.Intl.pluralLogic(
      servings,
      locale: localeName,
      other: '$servings raciones',
      one: '$servings ración',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanCooked => 'Cocinado';

  @override
  String get mealPlanMarkCooked => 'Marcar como cocinado';

  @override
  String get mealPlanUnmarkCooked => 'Marcar como no cocinado';

  @override
  String mealPlanShoppingListCreated(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Lista de la compra creada con $count artículos',
      one: 'Lista de la compra creada con $count artículo',
    );
    return '$_temp0';
  }

  @override
  String get mealPlanCouldNotAdd => 'No se pudo añadir la comida.';

  @override
  String get mealPlanCouldNotRemove => 'No se pudo quitar la comida.';

  @override
  String mealPlanRemovedSnackbar(String title) {
    return 'Quitado: $title';
  }

  @override
  String get mealPlanCouldNotUpdate => 'No se pudo actualizar la comida.';

  @override
  String get mealPlanPickRecipe => 'Elegir una receta';

  @override
  String get mealPlanCouldNotLoadRecipes => 'No se pudieron cargar las recetas';

  @override
  String get mealPlanNoRecipes => 'Aún no hay recetas';

  @override
  String get mealPlanAddRecipesDesc => 'Añade recetas para planificar comidas';

  @override
  String get mealPlanSearchRecipes => 'Buscar recetas…';

  @override
  String mealPlanNoMatch(String query) {
    return 'Ninguna receta coincide con «$query»';
  }

  @override
  String get mealPlanServingsSheet => 'Raciones';

  @override
  String get mealPlanFewerServings => 'Menos raciones';

  @override
  String get mealPlanMoreServings => 'Más raciones';

  @override
  String get accountAppBarTitle => 'Perfil';

  @override
  String get accountFailedLoadProfile =>
      'No se pudo cargar el perfil. Inténtalo de nuevo.';

  @override
  String get accountFailedSaveName => 'No se pudo guardar el nombre';

  @override
  String get accountEditYourName => 'Editar tu nombre';

  @override
  String get accountChangePassword => 'Cambiar contraseña';

  @override
  String get accountFillPasswordFields =>
      'Rellena todos los campos de contraseña.';

  @override
  String get accountPasswordMinLength =>
      'La nueva contraseña debe tener al menos 10 caracteres.';

  @override
  String get accountPasswordsMismatch => 'Las nuevas contraseñas no coinciden.';

  @override
  String get accountPasswordChanged => 'Contraseña cambiada';

  @override
  String get accountCurrentPassword => 'Contraseña actual';

  @override
  String get accountNewPassword => 'Nueva contraseña';

  @override
  String get accountConfirmPassword => 'Confirmar nueva contraseña';

  @override
  String get accountChangePasswordButton => 'Cambiar contraseña';

  @override
  String get accountTermsTitle => 'Condiciones del servicio';

  @override
  String get accountTermsBody =>
      'mitlist lo ofrece tropicalthink según las Condiciones del servicio publicadas en mitlist.me/terms. Los hogares de hasta cuatro miembros usan el servicio alojado gratis; los hogares más grandes necesitan una suscripción Premium. Usa el servicio de forma responsable y respeta la privacidad de las personas con las que compartes hogar.';

  @override
  String get accountDeleteAccount => 'Eliminar cuenta';

  @override
  String get accountDeleteAccountBody =>
      'Tu cuenta se eliminará para siempre: se cerrarán todas las sesiones, se borrarán tus credenciales y tu historial en los hogares compartidos quedará anónimo. No se puede deshacer.';

  @override
  String get accountLogOut => 'Cerrar sesión';

  @override
  String get accountDeleteAppStoreWarning =>
      'Tu suscripción es a través de la App Store. Eliminar tu cuenta no la cancela: cancélala primero en la App Store o seguirá renovándose.';

  @override
  String get accountDeletePlayWarning =>
      'Tu suscripción es a través de Google Play. Eliminar tu cuenta no la cancela: cancélala primero en Google Play o seguirá renovándose.';

  @override
  String get accountDeleteAccountButton => 'Eliminar cuenta';

  @override
  String get accountPreferencesSection => 'Preferencias';

  @override
  String get accountProductEventsTitle => 'Compartir cómo usas mitlist';

  @override
  String get accountProductEventsBody =>
      'Envía al servidor de mitlist, con tu cuenta, qué pasos de configuración y acciones de Inicio usas. Nunca nombres, listas ni nada que escribas.';

  @override
  String get accountAboutSection => 'Acerca de';

  @override
  String get accountExportRow => 'Exportar';

  @override
  String get accountAdvancedRow => 'Avanzado';

  @override
  String get accountHouseholdSection => 'Hogar';

  @override
  String accountSwitchToHousehold(String name) {
    return 'Cambiar a $name';
  }

  @override
  String get accountAppearance => 'Apariencia';

  @override
  String get accountAppearanceSystem => 'Sistema';

  @override
  String get accountAppearanceLight => 'Claro';

  @override
  String get accountAppearanceDark => 'Oscuro';

  @override
  String get accountTextSize => 'Tamaño del texto';

  @override
  String get accountTextSizeSmall => 'Pequeño';

  @override
  String get accountTextSizeDefault => 'Predeterminado';

  @override
  String get accountTextSizeLarge => 'Grande';

  @override
  String get accountTextSizeExtraLarge => 'Muy grande';

  @override
  String get accountBoldText => 'Texto en negrita';

  @override
  String get accountBoldTextHint =>
      'Tipografía más gruesa en toda la app para leer mejor';

  @override
  String get accountChangePasswordRow => 'Cambiar contraseña';

  @override
  String get accountVersion => 'Versión';

  @override
  String get accountDisplayRow => 'Pantalla e idioma';

  @override
  String get accountTermsRow => 'Condiciones del servicio';

  @override
  String get accountOpenDataRow => 'Datos abiertos';

  @override
  String get accountSupportRow => 'Apoyar a mitlist';

  @override
  String get accountServerRow => 'Servidor';

  @override
  String get accountOpenDataTitle => 'Atribución de datos abiertos';

  @override
  String get accountOpenDataBody =>
      'mitlist reconoce los nombres de alimentos en tu dispositivo. Los aprendió de Wikidata (wikidata.org), libre para todos (CC0), y de la lista de alimentos del Departamento de Agricultura de EE. UU. (USDA FoodData Central), que es de dominio público.';

  @override
  String get accountGuestTitle => 'Estás usando una cuenta de invitado';

  @override
  String get accountCreateFullAccount => 'Crear cuenta completa';

  @override
  String get accountExportEverything => 'Todos mis datos (JSON)';

  @override
  String get accountExportUnsupported =>
      'Este servidor aún no ofrece exportar todos tus datos.';

  @override
  String get accountExportCSV => 'Exportar gastos (CSV)';

  @override
  String get accountShareJSON => 'Compartir gastos (JSON)';

  @override
  String get accountCopyJSON => 'Copiar gastos (JSON)';

  @override
  String get accountExportCalendar => 'Exportar calendario (.ics)';

  @override
  String get accountJSONCopied => 'Gastos en JSON copiados al portapapeles';

  @override
  String get accountCreateAccountTitle => 'Crea tu cuenta';

  @override
  String get accountFillAllFields => 'Rellena todos los campos.';

  @override
  String get accountYourName => 'Tu nombre';

  @override
  String get accountYourNameHint => 'p. ej. Alejandro García';

  @override
  String get accountEmail => 'Correo electrónico';

  @override
  String get accountEmailHint => 'tu@ejemplo.com';

  @override
  String get accountPassword => 'Contraseña';

  @override
  String get accountCreatingAccount => 'Creando cuenta…';

  @override
  String get accountCreateAccount => 'Crear cuenta';

  @override
  String get accountCreatedWelcome => 'Cuenta creada. Te damos la bienvenida.';

  @override
  String get notificationsAppBarTitle => 'Notificaciones';

  @override
  String get notificationsMarkAllRead => 'Marcar como leídas';

  @override
  String get notificationsFailedLoad =>
      'No se pudieron cargar tus notificaciones. Revisa la conexión y vuelve a intentarlo.';

  @override
  String get notificationsFailedLoadMore =>
      'No se pudieron cargar las notificaciones anteriores. Inténtalo de nuevo en un momento.';

  @override
  String get notificationsFailedMarkAllRead =>
      'No se pudieron marcar como leídas. Inténtalo de nuevo en un momento.';

  @override
  String get notificationsFailedMarkRead => 'No se pudo marcar como leída.';

  @override
  String get notificationsNoHouseholdDesc =>
      'Crea un hogar o únete a uno para recibir notificaciones.';

  @override
  String get notificationsNoNotifications => 'Aún no hay notificaciones';

  @override
  String get notificationsNoNotificationsDesc =>
      'Cuando alguien añada una tarea, reparta un gasto o te mencione, aparecerá aquí.';

  @override
  String notificationsUnreadLabel(String title) {
    return 'No leída, $title';
  }

  @override
  String get notificationsSectionToday => 'Hoy';

  @override
  String get notificationsSectionYesterday => 'Ayer';

  @override
  String get notificationsSectionEarlier => 'Anteriores';

  @override
  String get notificationsTimeNow => 'ahora';

  @override
  String notificationsTimeMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String notificationsTimeHours(int hours) {
    return '$hours h';
  }

  @override
  String notificationsTimeDays(int days) {
    return '$days d';
  }

  @override
  String get notifPrefAppBarTitle => 'Preferencias de avisos';

  @override
  String get notifPrefFailedLoad =>
      'No se pudieron cargar las preferencias de notificaciones.';

  @override
  String get notifPrefFailedSave =>
      'No se pudo guardar esta preferencia. Comprueba tu conexión e inténtalo de nuevo.';

  @override
  String get notifPrefNoHouseholdDesc =>
      'Únete a un hogar o crea uno para configurar las notificaciones.';

  @override
  String get notifPrefNoPreferences => 'Aún no hay preferencias';

  @override
  String get notifPrefNoPreferencesDesc =>
      'Las preferencias se crean cuando te unes a un hogar. Si acabas de unirte, deberían aparecer en breve.';

  @override
  String get notifPrefGroupName => 'Notificaciones';

  @override
  String get notifPrefChoreDueDayOf =>
      'Mis tareas, la mañana del día que tocan';

  @override
  String get notifPrefListItemAdded => 'Artículo añadido a la lista';

  @override
  String get notifPrefExpenseCreated => 'Actividad de dinero';

  @override
  String get notifPrefExpenseCreatedDesc =>
      'Gastos, cargos recurrentes y pagos';

  @override
  String get notifPrefMealPlanChanged => 'Plan de comidas modificado';

  @override
  String get notifPrefWeeklyDigest => 'Resumen semanal';

  @override
  String get notifPrefPinwallReminders => 'Recordatorios';

  @override
  String get notifPrefPinwallRemindersDesc =>
      'Cuando vence una nota del tablón o un recordatorio de lista';

  @override
  String get notifPrefPushNotifications => 'Notificaciones push';

  @override
  String get notifPrefEmailNotifications => 'Notificaciones por correo';

  @override
  String get notifPrefEmailNotificationsDesc =>
      'Recibir recordatorios importantes por correo';

  @override
  String get shoppingTripAppBarTitle => 'De compras';

  @override
  String get shoppingTripChooseStore => 'Elegir tienda';

  @override
  String get shoppingTripNoLists => 'Aún no hay listas';

  @override
  String get shoppingTripNoListsDesc =>
      'Crea una lista de la compra para empezar a comprar';

  @override
  String get shoppingTripAllCaughtUp => 'Todo al día';

  @override
  String get shoppingTripAllCaughtUpDesc =>
      'No hay artículos pendientes en tus listas. Añade artículos a una lista para verlos aquí.';

  @override
  String get shoppingTripSortedByAisles => 'Ordenado por pasillos';

  @override
  String shoppingTripSortedByStoreAisles(String store) {
    return 'Ordenado por pasillos de $store';
  }

  @override
  String get shoppingTripFinish => 'Terminar compra';

  @override
  String shoppingTripBasketBar(num collected, String price) {
    return '/ $collected recogidos$price';
  }

  @override
  String shoppingTripItemsWorthDone(String amount) {
    return 'Compra hecha, $amount en la cesta';
  }

  @override
  String get shoppingTripAddExpense => 'Añadir gasto';

  @override
  String get shoppingTripFallbackList => 'Lista';

  @override
  String get scannerAppBarTitle => 'Escáner';

  @override
  String get scannerListHint =>
      'Haz una foto de una lista de la compra, escrita a mano o impresa. Se lee en este dispositivo.';

  @override
  String get scannerTakePhoto => 'Hacer una foto';

  @override
  String get scannerChooseFromGallery => 'Elegir de la galería';

  @override
  String get smartCaptureBack => 'Atrás';

  @override
  String get smartCaptureShowEnhanced => 'Mostrar mejorada';

  @override
  String get smartCaptureOriginal => 'Original';

  @override
  String get smartCaptureUseAnyway => 'Usar igualmente';

  @override
  String get smartCaptureUseScan => 'Usar escaneo';

  @override
  String get smartCaptureRetake => 'Repetir';

  @override
  String get smartCaptureReady => 'Listo';

  @override
  String get smartCaptureUsable => 'Aceptable';

  @override
  String get smartCaptureRetakeSuggested => 'Se sugiere repetir';

  @override
  String get liveSmartCaptureNoCamera => 'No hay cámara disponible.';

  @override
  String get liveSmartCaptureCouldNotOpen => 'No se pudo abrir la cámara.';

  @override
  String get liveSmartCaptureFrameList => 'Encuadra la lista';

  @override
  String get captureHintFindEdges => 'Encuadra los bordes de la lista';

  @override
  String get captureHintMoveCloser => 'Acércate más';

  @override
  String get captureHintEdgesFound => 'Bordes detectados';

  @override
  String get captureHintLeaveRoom => 'Deja algo de margen alrededor';

  @override
  String get guestCheckNotConfigured =>
      'El acceso como invitado no está disponible en esta versión de la app. Crea una cuenta.';

  @override
  String get guestCheckBlocked =>
      'La comprobación de registro no se pudo cargar. Revisa si hay un bloqueador y vuelve a intentarlo.';

  @override
  String get guestCheckFailed =>
      'No se pudo verificar el acceso como invitado. Vuelve a intentarlo.';

  @override
  String get inviteScanTorchTooltip => 'Encender o apagar la linterna';

  @override
  String get captureHintHoldSteady => 'No te muevas';

  @override
  String get captureHintClearerPhoto => 'Prueba con una foto más nítida';

  @override
  String get captureHintMoreLight => 'Busca más luz';

  @override
  String get captureHintReduceGlare => 'Evita los reflejos';

  @override
  String get captureHintReadyToScan => 'Listo para escanear';

  @override
  String get captureHintLooksUsable => 'Parece que sirve';

  @override
  String get liveSmartCaptureCameraUnavailable => 'Cámara no disponible';

  @override
  String get liveSmartCaptureGallery => 'Galería';

  @override
  String get liveSmartCaptureScan => 'Escanear';

  @override
  String get liveSmartCaptureCouldNotCapture => 'No se pudo capturar esa foto.';

  @override
  String get scanCheckPick =>
      'Toca lo que pone. Las líneas sin elegir no van a la lista.';

  @override
  String get scanCheckRest => 'Leído con claridad';

  @override
  String get scanCheckMissing => '¿Falta algo? Tócalo en la foto.';

  @override
  String get scanCheckAddLine => 'Añadir una línea';

  @override
  String get scanCheckAddPhoto => 'Añadir otra foto';

  @override
  String get scanCheckRetake => 'Hacer otra foto';

  @override
  String get scanCheckHard =>
      'Esta foto cuesta de leer. Más de cerca y con buena luz quizá se lea mejor.';

  @override
  String get scanCheckNothing =>
      'No se ha encontrado ninguna lista en esta foto.';

  @override
  String scanCheckProgress(int n, int count) {
    return 'Línea $n de $count';
  }

  @override
  String scanCheckOpenLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count líneas sin elegir se quedan fuera',
      one: '$count línea sin elegir se queda fuera',
    );
    return '$_temp0';
  }

  @override
  String get scanCheckOnList => 'Ya está en la lista';

  @override
  String scanCheckTopsUp(String item) {
    return 'Se suma a $item en la lista';
  }

  @override
  String get scanCheckTwice => 'Está dos veces, se añade una';

  @override
  String scanCheckWhat(int n) {
    return 'Línea $n: ¿qué pone?';
  }

  @override
  String get scanCheckWhatField => 'Lo que pone';

  @override
  String get scanCheckType => 'Escribir';

  @override
  String scanCheckPiece(int n) {
    return 'Foto de la línea $n';
  }

  @override
  String get scanCheckPhoto => 'Foto de la lista';

  @override
  String scanCheckPhotoNumber(int n) {
    return 'Foto $n';
  }

  @override
  String scanCheckPutBack(String item) {
    return 'Volver a poner $item';
  }

  @override
  String get liveSmartCaptureRefused =>
      'La cámara no tiene permiso. Dáselo en los ajustes del teléfono o elige una foto de la galería.';

  @override
  String get scanReviewReviewItems => 'Revisa la lista';

  @override
  String get scanReviewNotSure => 'Lectura dudosa';

  @override
  String scanReviewNotAddedYet(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count líneas aún no están en la lista',
      one: '$count línea aún no está en la lista',
    );
    return '$_temp0';
  }

  @override
  String get scanReviewLeaveOut => 'Dejar fuera';

  @override
  String get scanReviewIgnored => 'Descartados';

  @override
  String get scanReviewNewList => 'Nueva lista';

  @override
  String get scanReviewAddToWhichList => '¿Añadir a qué lista?';

  @override
  String get scanReviewNewListOption => 'Nueva lista…';

  @override
  String get scanReviewScannedList => 'Lista escaneada';

  @override
  String get scanReviewCreateList => 'Crear lista';

  @override
  String scanReviewRemoveItem(String item) {
    return 'Quitar $item';
  }

  @override
  String get scanReviewEditItem => 'Editar artículo';

  @override
  String get shareTargetAppBarTitle => 'Guardar en mitlist';

  @override
  String get shareTargetSharedText => 'Texto compartido';

  @override
  String get shareTargetSharedLinkTitle => 'Enlace compartido';

  @override
  String get shareTargetSharedItemsTitle => 'Artículos compartidos';

  @override
  String get shareTargetPasteHint => 'Pega o escribe el texto compartido aquí…';

  @override
  String get shareTargetAddPhotos => 'Añadir fotos';

  @override
  String shareTargetPhotosAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fotos añadidas',
      one: '$count foto añadida',
    );
    return '$_temp0';
  }

  @override
  String get shareTargetDestLists => 'Listas';

  @override
  String get shareTargetDestListsDesc =>
      'Guardar en una lista de la compra o de tareas';

  @override
  String get shareTargetDestPinwall => 'Tablón';

  @override
  String get shareTargetDestPinwallDesc =>
      'Publicar una nota (con fotos, si quieres) para tu hogar';

  @override
  String get shareTargetDestRecipes => 'Recetas';

  @override
  String get shareTargetDestRecipesDesc => 'Añadir a las recetas guardadas';

  @override
  String get shareTargetSelectHousehold => 'Seleccionar hogar';

  @override
  String get shareTargetSaved => 'Guardado';

  @override
  String get shareTargetFailedSave => 'No se pudo guardar. Inténtalo de nuevo.';

  @override
  String get shareTargetValidationText => 'Pega o escribe algo para guardar.';

  @override
  String get shareTargetValidationNote => 'Añade una nota o al menos una foto.';

  @override
  String get shareTargetValidationHousehold =>
      'Primero crea un hogar o únete a uno.';

  @override
  String get expenseCreationTitle => 'Añadir gasto';

  @override
  String get expenseCreationAmountHint => '0,00';

  @override
  String expenseCreationRateHint(String currency, String groupCurrency) {
    return 'Tasa: 1 $currency = ? $groupCurrency';
  }

  @override
  String get expenseCreationWhatsItFor => '¿Para qué es?';

  @override
  String get expenseCreationCategoryLabel => 'Categoría';

  @override
  String get expenseCreationDatePrefix => 'Fecha';

  @override
  String get expenseCategoryGroceries => 'Supermercado';

  @override
  String get expenseCategoryDining => 'Restaurantes';

  @override
  String get expenseCategoryTransport => 'Transporte';

  @override
  String get expenseCategoryUtilities => 'Suministros';

  @override
  String get expenseCategoryHousehold => 'Hogar';

  @override
  String get expenseCategoryEntertainment => 'Ocio';

  @override
  String get expenseCategoryHealth => 'Salud';

  @override
  String get expenseCategoryOther => 'Otros';

  @override
  String get expenseCreationNotesHint => 'Notas (opcional)';

  @override
  String expenseCreationStartsOn(String date) {
    return 'Empieza el $date';
  }

  @override
  String get expenseCreationRepeatNever => 'No se repite';

  @override
  String get expenseCreationRepeatNeverOption => 'Nunca';

  @override
  String get expenseCreationRepeatDaily => 'Se repite a diario';

  @override
  String get expenseCreationRepeatWeekly => 'Se repite cada semana';

  @override
  String get expenseCreationRepeatBiweekly => 'Se repite cada 2 semanas';

  @override
  String get expenseCreationRepeatMonthly => 'Se repite cada mes';

  @override
  String get expenseCreationRepeatQuarterly => 'Se repite cada trimestre';

  @override
  String get expenseCreationRepeatYearly => 'Se repite cada año';

  @override
  String expenseCreationRepeatCurrencyHint(String currency) {
    return 'Los gastos recurrentes se registran en $currency.';
  }

  @override
  String get expenseCreationRecurringTitle => 'Nuevo gasto recurrente';

  @override
  String get expenseCreationRecurringEditTitle => 'Editar gasto recurrente';

  @override
  String get expenseCreationRecurringAdded => 'Gasto recurrente añadido';

  @override
  String get expenseCreationRecurringSaved => 'Gasto recurrente actualizado';

  @override
  String get recurringEditTooltip => 'Editar';

  @override
  String get expenseCreationSplitMode => 'Modo de reparto';

  @override
  String expenseCreationSplitTotal(String amount) {
    return 'Total $amount';
  }

  @override
  String get expenseCreationSplitEqual => 'Igual';

  @override
  String get expenseCreationSplitExact => 'Exacto';

  @override
  String get expenseCreationSplitShares => 'Partes';

  @override
  String get expenseCreationSplitPercent => 'Porcentaje';

  @override
  String get expenseCreationSplitHintExact =>
      'Introduce la cantidad exacta que debe cada persona.';

  @override
  String get expenseCreationSplitHintPercent =>
      'Introduce la parte de cada persona; entre todas deben sumar el 100 %.';

  @override
  String get expenseCreationSplitHintShares =>
      'Reparte por partes: con 2 partes se paga el doble.';

  @override
  String get expenseCreationSplitHintEqual =>
      'Reparte el total a partes iguales entre los miembros elegidos.';

  @override
  String get expenseCreationSplitSharesLabel => 'Partes';

  @override
  String get expenseCreationSplitValuesAmount => 'Importe';

  @override
  String get expenseCreationSplitValuesPercent => '%';

  @override
  String get expenseCreationPaidBy => 'Pagado por';

  @override
  String get expenseCreationSplitWith => 'Repartir con';

  @override
  String get expenseCreationSelectSplitter =>
      'Selecciona al menos una persona con quien repartir.';

  @override
  String get expenseCreationEnterAmount =>
      'Introduce un importe arriba para ver cuánto le toca a cada uno.';

  @override
  String get expenseCreationValidationAmount =>
      'Introduce un importe válido mayor que cero.';

  @override
  String expenseCreationAmountAmbiguous(String whole) {
    return '¿Quieres decir $whole? Escríbelo sin separador de miles.';
  }

  @override
  String get expenseCreationValidationRate =>
      'Introduce una tasa de conversión mayor que cero.';

  @override
  String get expenseCreationRateAutoFilled =>
      'Tasa rellenada automáticamente. Puedes cambiarla.';

  @override
  String get expenseCreationExpenseAdded => 'Gasto añadido';

  @override
  String expenseCreationSummaryPaidBySplit(String payer, String how) {
    return 'Pagado por $payer · $how';
  }

  @override
  String get expenseCreationSummaryYou => 'ti';

  @override
  String get expenseCreationSplitHowEqual => 'a partes iguales';

  @override
  String get expenseCreationSplitHowExact => 'por importes exactos';

  @override
  String get expenseCreationSplitHowShares => 'por partes';

  @override
  String get expenseCreationSplitHowPercent => 'por porcentajes';

  @override
  String get expenseCreationEditSplitSemantic =>
      'Editar quién pagó y cómo se reparte';

  @override
  String get pinwallBoardLabel => 'Tablón';

  @override
  String get pinwallDragHint =>
      'Arrastra las notas para moverlas  ·  Pellizca para hacer zoom';

  @override
  String get pinwallAddNote => 'Añadir una nota';

  @override
  String pinwallPresenceHere(String names) {
    return 'Ahora aquí: $names';
  }

  @override
  String get pinwallCloseBoard => 'Cerrar el tablón';

  @override
  String get pinwallEmptyBoard =>
      'Aún no hay nada fijado.\nDeja una nota para la casa: la clave del wifi, un recordatorio, un agradecimiento.';

  @override
  String pinwallNoteSemantics(String user, String content) {
    return '$user · $content';
  }

  @override
  String pinwallReminderLabel(String text) {
    return 'Recordatorio · $text';
  }

  @override
  String pinwallRemindedLabel(String text) {
    return 'Avisado · $text';
  }

  @override
  String get pinwallChooseReminderDate => 'Elegir fecha de recordatorio';

  @override
  String get pinwallChooseReminderTime => 'Elegir hora de recordatorio';

  @override
  String get pinwallLinkTo => 'Vincular a…';

  @override
  String get pinwallRemoveLink => 'Quitar vínculo';

  @override
  String get pinwallOpenBoard => 'Abrir el tablón';

  @override
  String get pinwallLinkToChore => 'Vincular a una tarea, lista…';

  @override
  String get pinwallPickFutureTime => 'Elige una hora futura.';

  @override
  String get pinwallAllNotes => 'Todas las notas';

  @override
  String get pinwallPostHint => 'Deja una nota para la casa…';

  @override
  String get pinwallAddReminder => 'Añadir recordatorio';

  @override
  String pinwallReminderSet(String label) {
    return 'Recordatorio para $label. Toca para cambiar.';
  }

  @override
  String get pinwallClearReminder => 'Quitar recordatorio';

  @override
  String get pinwallAttachPhoto => 'Adjuntar foto';

  @override
  String get pinwallPinIt => 'Fijar';

  @override
  String get pinwallCouldNotLoadImage => 'No se pudo cargar la imagen.';

  @override
  String get pinwallRemoveFromPost => 'Quitar de la nota';

  @override
  String get pinwallCouldNotRemovePhoto => 'No se pudo quitar la foto.';

  @override
  String get pinwallLinkedList => 'Lista vinculada';

  @override
  String get pinwallLinkedChore => 'Tarea vinculada';

  @override
  String get pinwallLinkedExpense => 'Gasto vinculado';

  @override
  String get pinwallEditNote => 'Editar nota';

  @override
  String get pinwallNoteColor => 'Color';

  @override
  String get pinwallNoteSize => 'Tamaño';

  @override
  String get pinwallNoteSizeSmall => 'Pequeña';

  @override
  String get pinwallNoteSizeMedium => 'Mediana';

  @override
  String get pinwallNoteSizeLarge => 'Grande';

  @override
  String get pinwallColorYellow => 'Amarillo';

  @override
  String get pinwallColorPeach => 'Melocotón';

  @override
  String get pinwallColorMint => 'Menta';

  @override
  String get pinwallColorSky => 'Cielo';

  @override
  String get pinwallColorBlush => 'Rosa';

  @override
  String get pinwallColorLavender => 'Lavanda';

  @override
  String get pinwallCouldNotSaveNote => 'No se pudo guardar la nota.';

  @override
  String get sheetFailedChangesOpUpdatePinwallPost => 'Editar nota del tablón';

  @override
  String get pinwallPhotoNote => 'Nota con foto';

  @override
  String get pinwallAddPhotoMenu => 'Añadir foto';

  @override
  String get tonightBreakfast => 'Hoy · Desayuno';

  @override
  String get tonightLunch => 'Hoy · Almuerzo';

  @override
  String get accountLanguage => 'Idioma';

  @override
  String get accountLanguageSystem => 'Sistema';

  @override
  String get navHome => 'Inicio';

  @override
  String get navChores => 'Tareas';

  @override
  String get navMoney => 'Dinero';

  @override
  String get navLists => 'Listas';

  @override
  String get navKitchen => 'Cocina';

  @override
  String get offlineBannerTitle => 'Estado de sincronización';

  @override
  String get offlineBannerStatusOffline => 'Sin conexión';

  @override
  String get offlineBannerStatusPending => 'Pendiente';

  @override
  String get offlineBannerStatusFailed => 'Error';

  @override
  String get offlineBannerRetryHint =>
      'Los cambios se reintentarán automáticamente cuando se restablezca la conexión.';

  @override
  String get offlineBannerOfflineHint =>
      'Puedes seguir haciendo cambios sin conexión. Todo se sincronizará al reconectarte.';

  @override
  String get offlineBannerBarOffline =>
      'Sin conexión. Los cambios se sincronizarán al volver a conectarte';

  @override
  String offlineBannerSyncingCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Sincronizando $count cambios…',
      one: 'Sincronizando $count cambio…',
    );
    return '$_temp0';
  }

  @override
  String get initialSyncFailed => 'No se pudo actualizar. Toca para reintentar';

  @override
  String syncLastUpdated(String when) {
    return 'Última actualización: $when';
  }

  @override
  String initialSyncSavedCopy(String when) {
    return 'Copia guardada · última actualización: $when';
  }

  @override
  String offlineBannerFailedCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'No se pudieron sincronizar $count cambios',
      one: 'No se pudo sincronizar $count cambio',
    );
    return '$_temp0';
  }

  @override
  String get offlineBannerFailedOne => 'No se pudo sincronizar un cambio';

  @override
  String offlineBannerConflictCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cosas cambiaron dos veces. Elige cuáles se quedan.',
      one: '$count cosa cambió dos veces. Elige cuál se queda.',
    );
    return '$_temp0';
  }

  @override
  String get offlineBannerConflictOne =>
      'Cambió en dos sitios. Elige cuál se queda.';

  @override
  String get offlineBannerRetry => 'Reintentar';

  @override
  String get composerScanList => 'Escanear lista';

  @override
  String get composerAddItem => 'Añadir artículo';

  @override
  String get listItemViewPhoto => 'Ver foto';

  @override
  String get listItemAddPhoto => 'Añadir foto';

  @override
  String get listItemRemovePhoto => 'Quitar foto';

  @override
  String get listItemQuantityAmount => 'Cantidad';

  @override
  String get listItemNoteLabel => 'Nota';

  @override
  String listDetailProgress(int done, int total) {
    return '$done de $total hechos';
  }

  @override
  String listOpenCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Quedan $count',
      one: 'Queda $count',
      zero: 'Todo hecho',
    );
    return '$_temp0';
  }

  @override
  String get listSortListView => 'Vista de lista';

  @override
  String listItemAddedBy(String name) {
    return 'Lo añadió $name';
  }

  @override
  String listItemMarkUnchecked(String name) {
    return 'Desmarcar $name';
  }

  @override
  String listItemMarkChecked(String name) {
    return 'Marcar $name';
  }

  @override
  String listItemViewPhotoFor(String name) {
    return 'Ver foto de $name';
  }

  @override
  String listItemRetryPhotoFor(String name) {
    return 'No se envió la foto de $name. Reintentar';
  }

  @override
  String get listItemFailedSave =>
      'No se pudo guardar. Toca la barra de sincronización para reintentar';

  @override
  String get listItemUnit => 'Unidad';

  @override
  String get listItemMoveUp => 'Subir';

  @override
  String get listItemMoveDown => 'Bajar';

  @override
  String get pinwallMoveLeft => 'Mover a la izquierda';

  @override
  String get pinwallMoveRight => 'Mover a la derecha';

  @override
  String listEditDetailsFor(String name) {
    return 'Detalles de $name';
  }

  @override
  String get listEditUnitAdd => 'Añadir una unidad';

  @override
  String listEditUnitValue(String unit) {
    return 'Unidad: $unit';
  }

  @override
  String get listEditPriceAdd => 'Añadir un precio';

  @override
  String listEditPriceValue(String price) {
    return 'Precio: $price';
  }

  @override
  String get listEditNoteAdd => 'Añadir una nota';

  @override
  String listEditNoteValue(String note) {
    return 'Nota: $note';
  }

  @override
  String get listEditClearUnit => 'Quitar la unidad';

  @override
  String get listEditClearPrice => 'Quitar el precio';

  @override
  String get listEditBack => 'Volver a los detalles';

  @override
  String listEditDeleteItem(String name) {
    return 'Eliminar $name';
  }

  @override
  String get listEditUnitPieces => 'uds.';

  @override
  String get listEditUnitPack => 'paquete';

  @override
  String get listEditUnitCan => 'lata';

  @override
  String get listEditUnitBottle => 'botella';

  @override
  String get listItemOneLess => 'Uno menos';

  @override
  String get listItemOneMore => 'Uno más';

  @override
  String get scanReadingList => 'Leyendo tu lista…';

  @override
  String get scanCouldNotProcess =>
      'No se pudo procesar la imagen. Inténtalo de nuevo.';

  @override
  String get scanSnapYourList => 'Haz una foto de tu lista';

  @override
  String get scanTakePhoto => 'Hacer una foto';

  @override
  String get scanChooseFromGallery => 'Elegir de la galería';

  @override
  String get appDialogClose => 'Cerrar';

  @override
  String get shellNotifications => 'Notificaciones';

  @override
  String get shellAccount => 'Cuenta';

  @override
  String get currencyDropdownLabel => 'Moneda';

  @override
  String get passwordStrengthWeak => 'Débil';

  @override
  String get passwordStrengthFair => 'Regular';

  @override
  String get passwordStrengthGood => 'Buena';

  @override
  String get passwordStrengthStrong => 'Fuerte';

  @override
  String get checkToggleChecked => 'Marcado';

  @override
  String get checkToggleNotChecked => 'No marcado';

  @override
  String get calendarTomorrow => 'Mañana';

  @override
  String get authLoginEmail => 'Correo electrónico';

  @override
  String get authLoginYouExample => 'tu@ejemplo.com';

  @override
  String get authLoginPassword => 'Contraseña';

  @override
  String get authLoginForgotPassword => '¿Olvidaste la contraseña?';

  @override
  String get authLoginFillAllFields => 'Rellena todos los campos.';

  @override
  String get authLoginEmailRequired => 'El correo electrónico es obligatorio.';

  @override
  String get authLoginPasswordRequired => 'La contraseña es obligatoria.';

  @override
  String get authLoginRememberMe => 'Recordarme';

  @override
  String get authLoginGoogle => 'Continuar con Google';

  @override
  String get authLoginApple => 'Continuar con Apple';

  @override
  String get authLoginNoMethods =>
      'Este servidor no tiene ningún método de inicio de sesión activado. Quien lo administra debe activar el acceso por correo o conectar Google o Apple.';

  @override
  String get authLoginWithEmailButton => 'Iniciar sesión con correo';

  @override
  String get authSignupWithEmailButton => 'Registrarse con correo';

  @override
  String get authSignupGuestPrompt => '¿Solo quieres mirar?';

  @override
  String get authVerifyTitle => 'Verifica tu correo';

  @override
  String authVerifyBody(String email) {
    return 'Introduce el código que enviamos a $email.';
  }

  @override
  String get authVerifyCodeLabel => 'Código de verificación';

  @override
  String get authVerifyCodeHint => 'Código de 8 caracteres del correo';

  @override
  String get authVerifyButton => 'Verificar';

  @override
  String get authVerifyResend => 'Enviar un código nuevo';

  @override
  String get authVerifySent =>
      'Te enviamos un código nuevo. Revisa tu bandeja de entrada y la carpeta de spam.';

  @override
  String get authVerifyInvalid => 'Ese código no es válido o ha caducado.';

  @override
  String get authVerifyCodeRequired => 'Introduce el código de tu correo.';

  @override
  String get authLoginUnverified =>
      'Tu correo aún no está verificado. Verifícalo para iniciar sesión.';

  @override
  String get accountVerifyPendingTitle => 'Termina de configurar tu cuenta';

  @override
  String accountVerifyPendingBody(String email) {
    return 'Enviamos un código a $email. Introdúcelo para terminar de crear tu cuenta.';
  }

  @override
  String get accountVerifyEnterCode => 'Introducir código';

  @override
  String get accountVerifyUseDifferentAddress => 'Usar otra dirección';

  @override
  String get accountVerifyLater =>
      'Puedes introducir el código en cualquier momento desde tu página de cuenta.';

  @override
  String get accountUpgradeWithEmail => 'Usar correo y contraseña';

  @override
  String get oauthBackToAccount => 'Volver a la cuenta';

  @override
  String authLoginOAuthUnsupported(String provider) {
    return 'El inicio de sesión con $provider solo está disponible en web, Android e iOS por ahora.';
  }

  @override
  String get authLoginResetPasswordTitle => 'Restablecer contraseña';

  @override
  String get authLoginSendResetCode => 'Enviar código';

  @override
  String get authLoginResetCodeLabel => 'Código de recuperación';

  @override
  String get authLoginResetCodeHint => 'Pega el código de tu correo';

  @override
  String get authLoginResetPasswordButton => 'Restablecer contraseña';

  @override
  String get authServerLink => 'Elige tu servidor';

  @override
  String get authServerSheetTitle => 'Elige tu servidor';

  @override
  String get authServerSheetBody =>
      'Escribe la dirección en la que abres mitlist o escanea el código de la app web (mitlist en tu teléfono). Déjalo vacío para usar el servidor predeterminado.';

  @override
  String get authServerUrlLabel => 'Dirección del servidor';

  @override
  String get authServerUrlHint => 'mitlist.example.com';

  @override
  String get authServerUrlInvalid =>
      'Escribe la dirección en la que abres mitlist, por ejemplo mitlist.example.com. La app necesita https.';

  @override
  String get authServerUnreachable =>
      'Ningún servidor de mitlist respondió en esta dirección.';

  @override
  String get authServerSave => 'Usar este servidor';

  @override
  String get authServerReset => 'Volver al servidor predeterminado';

  @override
  String get authServerNoDefault =>
      'Esta versión no tiene servidor predeterminado. Introduce la dirección de tu servidor para continuar.';

  @override
  String get authLoginResetCodeSent =>
      'Si ese correo existe, se ha enviado un código de restablecimiento.';

  @override
  String get authEmailDown =>
      'Ahora mismo no podemos enviar correos. Inténtalo más tarde.';

  @override
  String get authEmailDownOthers =>
      'Ahora mismo no podemos enviar correos. Usa otra de las opciones o inténtalo más tarde.';

  @override
  String get authEmailDelayed =>
      'Ahora mismo no salen los correos. Tu código llegará en cuanto vuelvan a salir.';

  @override
  String get authLoginResetUnavailable =>
      'Este servidor no puede enviar correos, así que aquí no se puede restablecer la contraseña. Pide ayuda a quien lo administra.';

  @override
  String get authSignupEmailTaken =>
      'Ya existe una cuenta con este correo. Inicia sesión.';

  @override
  String get authLoginResetFillAllFields =>
      'Rellena el código y ambos campos de contraseña.';

  @override
  String get authLoginResetSuccess =>
      'Contraseña actualizada. Has iniciado sesión.';

  @override
  String get authLinkOpenInApp => 'Abrir en la app de mitlist';

  @override
  String get authLinkContinueInBrowser => 'Continuar en el navegador';

  @override
  String get authLinkBackToLogin => 'Volver a iniciar sesión';

  @override
  String get authVerifyLinkBody =>
      'Estás a un toque. Verifica en la app que instalaste o aquí mismo en el navegador.';

  @override
  String get authVerifyLinkMissing =>
      'A este enlace le falta el código. Introduce el código de tu correo.';

  @override
  String get authVerifyLinkVerifying => 'Verificando tu correo…';

  @override
  String get authVerifyLinkSuccess => 'Correo verificado. Ya estás dentro.';

  @override
  String get authResetTitle => 'Elige una nueva contraseña';

  @override
  String get authResetBody =>
      'Elige una nueva contraseña para tu cuenta. Iniciarás sesión en cuanto se guarde.';

  @override
  String get authResetSubmit => 'Guardar contraseña e iniciar sesión';

  @override
  String get authResetInvalidCode =>
      'Ese código no es válido o ha caducado. Pide uno nuevo desde la pantalla de inicio de sesión.';

  @override
  String get authSignupEmail => 'Correo electrónico';

  @override
  String get authSignupEmailHint => 'tu@ejemplo.com';

  @override
  String get authSignupPassword => 'Contraseña';

  @override
  String get authSignupCreateAccount => 'Crear cuenta';

  @override
  String get authSignupHaveAccount => '¿Ya tienes cuenta?';

  @override
  String get authSignupClosedTitle => 'Este servidor no acepta cuentas nuevas';

  @override
  String get authSignupClosedBody =>
      'Inicia sesión si ya tienes una cuenta o pregunta a quien gestiona este servidor.';

  @override
  String get authSignupInviteTitle =>
      'Aquí las cuentas nuevas necesitan una invitación';

  @override
  String get authSignupInviteBody =>
      'Abre el enlace de invitación que te envió alguien de tu hogar y regístrate desde ahí.';

  @override
  String get authSignupSignInLink => 'Iniciar sesión';

  @override
  String get authSignupFillAllFields => 'Rellena todos los campos.';

  @override
  String get authSignupPasswordMinLength =>
      'La contraseña debe tener al menos 10 caracteres.';

  @override
  String get authPasswordTooLong =>
      'La contraseña es demasiado larga. Usa como máximo 72 caracteres, menos si lleva acentos o emojis.';

  @override
  String get authEmailInvalid => 'Escribe un correo electrónico válido.';

  @override
  String get authSignupNameRequired => 'El nombre es obligatorio.';

  @override
  String get authSignupEmailRequired => 'El correo electrónico es obligatorio.';

  @override
  String get authSignupPasswordRequired => 'La contraseña es obligatoria.';

  @override
  String get passwordRequirementLength => 'Al menos 10 caracteres';

  @override
  String get authSignupNameHint => 'Tu nombre';

  @override
  String get authSignupTermsPrefix => 'Al crear una cuenta, aceptas nuestros ';

  @override
  String get authSignupAnd => ' y ';

  @override
  String get authSignupPeriod => '.';

  @override
  String get authSignupPrivacyPolicy => 'Política de privacidad';

  @override
  String get authSignupTermsP1 =>
      'Usa mitlist de forma responsable. El contenido compartido del hogar es visible para los miembros de ese hogar.';

  @override
  String get authSignupTermsP2 =>
      'No subas contenido ilegal, no suplantes a otros ni abuses del servicio. Las cuentas y los datos compartidos pueden eliminarse por uso indebido.';

  @override
  String get authSignupTermsP3 =>
      'Los hogares de hasta cuatro miembros usan el servicio alojado gratis. Los hogares más grandes necesitan una suscripción Premium, que puedes cancelar en cualquier momento. Guarda tu propia exportación de todo lo importante.';

  @override
  String get legalReadFullText => 'Leer el texto completo';

  @override
  String get authSignupPrivacyP1 =>
      'mitlist guarda los datos de la cuenta y el contenido del hogar necesarios para que la app funcione.';

  @override
  String get authSignupPrivacyP2 =>
      'Los datos compartidos como listas, tareas, gastos y recetas son visibles para otros miembros del mismo hogar.';

  @override
  String get authSignupPrivacyP3 =>
      'Comparte solo la información que no te importe tener en un espacio compartido del hogar.';

  @override
  String get authJoinInvitedTo => 'Te han invitado a unirte a';

  @override
  String authJoinMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count miembros',
      one: '$count miembro',
    );
    return '$_temp0';
  }

  @override
  String get authJoinAccept => 'Aceptar invitación';

  @override
  String get authJoinDecline => 'Rechazar';

  @override
  String get authJoinCheckingInvite => 'Comprobando la invitación…';

  @override
  String get authJoinExpired => 'Esta invitación ha caducado. Pide una nueva.';

  @override
  String get authJoinTitle => 'Unirse al hogar';

  @override
  String get authJoinSignInToJoin => 'Inicia sesión para unirte';

  @override
  String get authJoinCreateToJoin => 'Crea una cuenta para unirte';

  @override
  String get authJoinCouldNotLoad =>
      'No se pudieron cargar los detalles de la invitación.';

  @override
  String get authJoinJoining => 'Uniéndote…';

  @override
  String get authJoinYoureIn => 'Ya estás dentro.';

  @override
  String authJoinInviteCodeSemantic(String code) {
    return 'Código de invitación: $code';
  }

  @override
  String authJoinErrorWithHint(String error) {
    return '$error\n\nTambién puedes introducir un código desde el selector de hogares.';
  }

  @override
  String get authOnboardingHaveCode => '¿Tienes un código de invitación?';

  @override
  String get authOnboardingNameTitle => 'Ponle nombre a tu hogar';

  @override
  String get authOnboardingNameBody => 'Puedes cambiarlo más tarde.';

  @override
  String get authOnboardingPinIt => 'Crear hogar';

  @override
  String get authOnboardingInviteTitle => 'Invita a tu gente';

  @override
  String get authOnboardingInviteBody =>
      'Comparte este código. Quien lo introduzca se unirá a tu hogar.';

  @override
  String get authOnboardingGoToBoard => 'Continuar';

  @override
  String get authOnboardingResolving => 'Abriendo tu hogar…';

  @override
  String get hubStatsChores => 'Tareas';

  @override
  String get hubStatsDue => 'pendientes';

  @override
  String get hubStatsBalance => 'Saldo';

  @override
  String get hubStatsLists => 'Listas';

  @override
  String get hubStatsReminders => 'Recordatorios';

  @override
  String get hubStatsPinwallReminder => 'recordatorio del tablón';

  @override
  String get hubStatsPinwallReminders => 'recordatorios del tablón';

  @override
  String get hubQuickAddTitle => 'Añadir rápido';

  @override
  String get hubQuickAddChore => 'Añadir tarea';

  @override
  String get hubQuickAddExpense => 'Añadir gasto';

  @override
  String get hubQuickAddNote => 'Fijar una nota';

  @override
  String get hubQuickAddList => 'Nueva lista';

  @override
  String get hubActivityTitle => 'Actividad';

  @override
  String get hubActivityEmpty =>
      'Aún no hay actividad.\nAquí aparecerá lo que pase en tu hogar.';

  @override
  String get hubActivityError =>
      'No se pudo cargar la actividad. Desliza hacia abajo para reintentar.';

  @override
  String get storePickerTitle => 'Elegir tienda';

  @override
  String get storePickerNoStore => 'Sin tienda';

  @override
  String get storePickerNoStoreDesc =>
      'Ordenar por categoría, no por la distribución de una tienda';

  @override
  String get storePickerLoadError => 'No se pudieron cargar las tiendas.';

  @override
  String get smartCaptureLaunchTitle => 'Revisar foto';

  @override
  String get hubQuickAddToList => 'Añadir a una lista';

  @override
  String get hubQuickAddShoppingTrip => 'Ir a comprar';

  @override
  String get appBottomSheetDiscardTitle => '¿Descartar cambios?';

  @override
  String get appBottomSheetDiscardBody => 'Tienes cambios sin guardar.';

  @override
  String get appBottomSheetKeepEditing => 'Seguir editando';

  @override
  String get sheetExpenseDetailTitle => 'Detalles del gasto';

  @override
  String get sheetExpenseDetailSplits => 'Reparto';

  @override
  String get sheetSettlementTitle => 'Registrar pago';

  @override
  String get sheetGroupSettingsTitle => 'Ajustes del hogar';

  @override
  String get sheetGroupSettingsName => 'Nombre del hogar';

  @override
  String get sheetGroupSettingsSaved => 'Ajustes guardados';

  @override
  String get sheetGroupSettingsCurrencyLocked =>
      'La moneda no se puede cambiar una vez que el hogar ha registrado un gasto, un pago o un gasto recurrente.';

  @override
  String get sheetGroupSettingsTimeZone => 'Zona horaria';

  @override
  String get sheetGroupSettingsTimeZoneDesc =>
      'Los días de las tareas y de los gastos recurrentes se cuentan en esta zona horaria.';

  @override
  String sheetGroupSettingsUseDeviceTimeZone(String zone) {
    return 'Usar la zona horaria de este teléfono ($zone)';
  }

  @override
  String get notificationRecurringExpensePausedTitle =>
      'Gasto recurrente en pausa';

  @override
  String notificationRecurringExpensePausedMemberLeft(String expense) {
    return '$expense se ha pausado: la persona que lo paga ha dejado el hogar. Elige quién lo paga ahora para reanudarlo.';
  }

  @override
  String notificationRecurringExpensePausedCurrency(String expense) {
    return '$expense se ha pausado: no está en la moneda del hogar. Cámbialo a la moneda del hogar para reanudarlo.';
  }

  @override
  String get sheetGroupSettingsLeave => 'Salir del hogar';

  @override
  String get sheetGroupSettingsLeaveConfirm =>
      'Lo que añadiste se queda aquí para los demás. El dinero pendiente sigue pendiente: lo encuentras en «Perfil».';

  @override
  String get sheetGroupSettingsLeaveAction => 'Salir';

  @override
  String sheetGroupSettingsLeftHousehold(String name) {
    return 'Saliste de $name';
  }

  @override
  String householdGoneNotice(String name) {
    return 'Ya no estás en $name';
  }

  @override
  String get sheetGroupSettingsDelete => 'Eliminar hogar';

  @override
  String get sheetGroupSettingsDeleteConfirm =>
      'Este hogar y todos sus datos se eliminarán para siempre. No se puede deshacer.';

  @override
  String get sheetRecipeAddToListTitle => 'Añadir a la lista';

  @override
  String sheetRecipeAddToListAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artículos añadidos',
      one: '$count artículo añadido',
    );
    return '$_temp0';
  }

  @override
  String get sheetJoinTitle => 'Unirse al hogar';

  @override
  String get sheetJoinCodeLabel => 'Código de invitación';

  @override
  String get sheetJoinJoin => 'Unirse';

  @override
  String get joinPasteButton => 'Pegar';

  @override
  String get joinScanButton => 'Escanear';

  @override
  String get joinScanTitle => 'Escanear código de invitación';

  @override
  String get joinScanHint =>
      'Apunta la cámara al código QR de invitación del hogar';

  @override
  String get joinScanCameraError =>
      'No se pudo abrir la cámara. Revisa los permisos de cámara e inténtalo de nuevo.';

  @override
  String get joinPasteFilled => 'Código de invitación pegado';

  @override
  String get joinPasteNoCode =>
      'No se encontró ningún código o enlace de invitación en el portapapeles';

  @override
  String get sheetCreateHouseholdTitle => 'Crear hogar';

  @override
  String get sheetCreateHouseholdName => 'Nombre del hogar';

  @override
  String get sheetCreateHouseholdNameHint => 'p. ej. Piso 4B';

  @override
  String get sheetInviteTitle => 'Invitar al hogar';

  @override
  String get sheetInviteCopy => 'Copiar enlace';

  @override
  String get sheetInviteCopied => 'Enlace de invitación copiado';

  @override
  String get sheetInviteShare => 'Compartir enlace';

  @override
  String get sheetCreateListTitle => 'Nueva lista';

  @override
  String get sheetCreateListName => 'Nombre de la lista';

  @override
  String get sheetCreateListNameHint => 'p. ej. Compra semanal';

  @override
  String get sheetCreateListType => 'Tipo';

  @override
  String get sheetCreateListTypeShopping => 'Compra';

  @override
  String get sheetCreateListTypeTodo => 'Tareas';

  @override
  String get sheetCreateListTypeCustom => 'Personalizada';

  @override
  String get sheetCostSummaryTitle => 'Resumen de costes';

  @override
  String get sheetCostSummaryTotal => 'Total';

  @override
  String get sheetConflictTitle => '¿Cuál se queda?';

  @override
  String get sheetConflictKeep => 'Conservar';

  @override
  String get sheetConflictNone => 'No hay nada que resolver.';

  @override
  String get sheetConflictItemChanged => 'Un artículo ha cambiado';

  @override
  String get sheetConflictExpenseChanged => 'Un gasto ha cambiado';

  @override
  String sheetConflictField(String label, String value) {
    return '$label: $value';
  }

  @override
  String get sheetConflictNothingShown => 'Sin cambios visibles';

  @override
  String get sheetConflictBought => 'Comprado';

  @override
  String get sheetConflictNotBought => 'No comprado';

  @override
  String get sheetConflictDescription =>
      'Se cambió en otro sitio mientras lo editabas.';

  @override
  String get sheetConflictLocal => 'Lo tuyo';

  @override
  String get sheetConflictServer => 'Lo otro';

  @override
  String get sheetConflictKeepLocal => 'Conservar lo tuyo';

  @override
  String get sheetConflictKeepServer => 'Conservar lo otro';

  @override
  String get sheetFailedChangesTitle => 'Cambios no guardados';

  @override
  String get sheetFailedChangesDescription =>
      'Estos cambios no se pudieron guardar. Puedes volver a intentarlo o descartarlos.';

  @override
  String get sheetFailedChangesRetryAll => 'Reintentar todo';

  @override
  String get sheetFailedChangesDiscard => 'Descartar';

  @override
  String get sheetFailedChangesRetry => 'Reintentar';

  @override
  String get sheetFailedChangesEmpty =>
      'No hay cambios sin guardar. Todo está sincronizado o a la espera de reintentarse.';

  @override
  String get sheetFailedChangesOpAddItem => 'Añadir artículo';

  @override
  String get sheetFailedChangesOpUpdateItem => 'Actualizar artículo';

  @override
  String get sheetFailedChangesOpDeleteItem => 'Eliminar artículo';

  @override
  String get sheetFailedChangesOpReorderItems => 'Reordenar lista';

  @override
  String get sheetFailedChangesOpCreateExpense => 'Añadir gasto';

  @override
  String get sheetFailedChangesOpUpdateExpense => 'Actualizar gasto';

  @override
  String get sheetFailedChangesOpDeleteExpense => 'Eliminar gasto';

  @override
  String get sheetFailedChangesOpCreateRecipe => 'Añadir receta';

  @override
  String get sheetFailedChangesOpUpdateRecipe => 'Actualizar receta';

  @override
  String get sheetFailedChangesOpDeleteRecipe => 'Eliminar receta';

  @override
  String get sheetFailedChangesOpCompleteChore => 'Completar tarea';

  @override
  String get sheetFailedChangesOpSkipChore => 'Saltar tarea';

  @override
  String get sheetFailedChangesOpRescheduleChore => 'Reprogramar tarea';

  @override
  String get sheetFailedChangesOpUndoChore => 'Deshacer tarea';

  @override
  String get sheetFailedChangesOpCreatePinwallPost => 'Publicar en el tablón';

  @override
  String get sheetFailedChangesOpDeletePinwallPost =>
      'Eliminar nota del tablón';

  @override
  String get sheetFailedChangesOpChange => 'Cambio';

  @override
  String get sheetGroupSettingsChoreZonesUpdated =>
      'Zonas de tareas actualizadas';

  @override
  String get sheetGroupSettingsRemoveMember => 'Quitar miembro';

  @override
  String sheetGroupSettingsRemoveMemberConfirm(String name) {
    return '¿Quitar a $name de este hogar?';
  }

  @override
  String sheetGroupSettingsMemberRemoved(String name) {
    return '$name ya no está en el hogar';
  }

  @override
  String get sheetGroupSettingsHouseholdDeleted => 'Hogar eliminado';

  @override
  String get sheetGroupSettingsDescriptionHint =>
      'Unas palabras sobre este hogar';

  @override
  String get sheetGroupSettingsChoreZonesLabel => 'Zonas de tareas';

  @override
  String get sheetGroupSettingsChoreZonesDesc =>
      'Zonas de tu hogar para agrupar tareas. Aparecen al añadir una tarea.';

  @override
  String get sheetGroupSettingsAddZone => 'Añadir zona';

  @override
  String get sheetGroupSettingsZoneHint => 'Cocina, Baño…';

  @override
  String get sheetGroupSettingsSaveZones => 'Guardar zonas';

  @override
  String get sheetGroupSettingsMembersLabel => 'Miembros';

  @override
  String get sheetGroupSettingsFormerMembersLabel => 'Antiguos miembros';

  @override
  String get sheetGroupSettingsFormerMember => 'Ya no forma parte del hogar';

  @override
  String sheetGroupSettingsVeryBigNote(int count) {
    return 'Aquí viven $count personas. mitlist está pensado para hogares de hasta unas 300, así que algunas pantallas pueden tardar un poco más.';
  }

  @override
  String get listSectionMenu => 'Sección';

  @override
  String get listSectionPickTitle => 'De quién es esta lista?';

  @override
  String get listSectionWholeHousehold => 'Todo el hogar';

  @override
  String get sectionsTitle => 'Secciones';

  @override
  String get sectionsHint =>
      'Plantas o cocinas de un hogar grande. Las listas y los repartos pueden ser de una sección.';

  @override
  String get sectionsAdd => 'Añadir una sección';

  @override
  String get sectionsJoin => 'Unirme';

  @override
  String get sectionsLeave => 'Salir';

  @override
  String get sectionsChange => 'Cambiar sección';

  @override
  String get sectionsDelete => 'Eliminar sección';

  @override
  String get sectionsNameHint => 'Cocina 2';

  @override
  String sectionsPeople(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personas',
      one: '1 persona',
      zero: 'Nadie todavía',
    );
    return '$_temp0';
  }

  @override
  String get sheetGroupSettingsInvite => 'Invitar';

  @override
  String sheetGroupSettingsRemoveMemberTooltip(String name) {
    return 'Quitar a $name';
  }

  @override
  String get tonightRecipe => 'Receta';

  @override
  String get tonightHeader => 'Esta noche';

  @override
  String get tonightCook => 'Cocinar';

  @override
  String get tonightNothingPlanned => 'Nada previsto para esta noche';

  @override
  String get tonightPlanDinner => 'Planificar la cena';

  @override
  String activityAddedToList(String name, String when) {
    return 'Añadido a una lista: $name · $when';
  }

  @override
  String activityAddedToNamedList(String name, String list, String when) {
    return 'Añadido a $list: $name · $when';
  }

  @override
  String activityAddedItemToList(String when) {
    return 'Un artículo añadido a una lista · $when';
  }

  @override
  String activityLoggedExpense(String name, String when) {
    return 'Gasto añadido: $name · $when';
  }

  @override
  String activityChangedExpenseAmount(
      String name, String before, String after, String when) {
    return 'Gasto cambiado: $name, de $before a $after · $when';
  }

  @override
  String activityEditedExpense(String name, String when) {
    return 'Gasto cambiado: $name · $when';
  }

  @override
  String activityEditedExpenseGeneric(String when) {
    return 'Un gasto cambiado · $when';
  }

  @override
  String activityLoggedExpenseGeneric(String when) {
    return 'Un gasto añadido · $when';
  }

  @override
  String activityCompletedChore(String name, String when) {
    return 'Hecho: $name · $when';
  }

  @override
  String activityCompletedChoreGeneric(String when) {
    return 'Una tarea hecha · $when';
  }

  @override
  String activitySavedRecipe(String name, String when) {
    return 'Receta guardada: $name · $when';
  }

  @override
  String activitySavedRecipeGeneric(String when) {
    return 'Una receta guardada · $when';
  }

  @override
  String activityPlannedMeal(String name, String when) {
    return 'Comida planeada: $name · $when';
  }

  @override
  String activityUpdatedMealPlan(String when) {
    return 'Plan de comidas actualizado · $when';
  }

  @override
  String get activityYou => 'Tú';

  @override
  String get activityMember => 'Miembro';

  @override
  String inviteLinkShareText(String link, String code) {
    return 'Únete a mi hogar en mitlist.\nAbre este enlace: $link\nO abre mitlist e introduce el código: $code';
  }

  @override
  String get recurringTomorrow => 'Mañana';

  @override
  String get recurringCouldNotUpdate =>
      'No se pudo actualizar el gasto recurrente.';

  @override
  String get recurringCouldNotDelete =>
      'No se pudo eliminar el gasto recurrente.';

  @override
  String get recipeAddToListNoLists => 'Sin listas';

  @override
  String get recipeAddToListCreateListFirst =>
      'Crea primero una lista para añadir ingredientes';

  @override
  String get costSummaryNoPrices =>
      'Aún no hay precios. Toca un artículo y añade su precio para ver cuánto cuesta la compra.';

  @override
  String get costSummaryNotAvailable => 'N/D';

  @override
  String get costSummaryEqualShare => 'Parte igual por persona';

  @override
  String get costSummaryItemsWithPrices => 'Artículos con precios';

  @override
  String get costSummaryNone => 'Ninguno';

  @override
  String get costSummaryGenerateExpense => 'Generar gasto';

  @override
  String get createListShoppingDesc =>
      'Ideal para la compra y recados con cantidades.';

  @override
  String get createListNameRequired => 'El nombre de la lista es obligatorio';

  @override
  String get createListCreated => 'Lista creada';

  @override
  String get joinCodeFormatHint =>
      'Los códigos tienen el formato PALABRA-PALABRA-X7WM2K9PQ6R8S. Pregunta a quien te invitó.';

  @override
  String get joinCodeFormatHintSpoken =>
      'Las cuatro letras o el código de la invitación.';

  @override
  String inviteCodeLabel(String code) {
    return 'Código de invitación: $code';
  }

  @override
  String get inviteQrTitle => 'Código QR de invitación al hogar';

  @override
  String get inviteQrSemantic => 'QR de invitación al hogar';

  @override
  String get inviteQrHint =>
      'Escanea el código con la cámara del teléfono para unirte o comparte el código de abajo.';

  @override
  String get inviteGenerating => 'Generando…';

  @override
  String get inviteNewCode => 'Nuevo código';

  @override
  String get createHouseholdCreated => 'Hogar creado';

  @override
  String get createHouseholdDescriptionOptional => 'Descripción (opcional)';

  @override
  String get oauthMissingParams => 'Faltan datos en la respuesta de OAuth.';

  @override
  String get oauthSigningYouIn => 'Iniciando sesión';

  @override
  String get expenseCreationSharesNegative =>
      'Las partes no pueden ser negativas.';

  @override
  String get expenseCreationSharesWhole =>
      'Las partes son números enteros, como 1 o 2.';

  @override
  String get expenseCreationAssignShare => 'Asigna al menos una parte.';

  @override
  String get expenseCreationCouldNotLoadMembers =>
      'No se pudieron cargar los miembros del hogar.';

  @override
  String get expenseCreationJoinHouseholdSplit =>
      'Únete a un hogar o crea uno para repartir este gasto.';

  @override
  String get expenseDetailFailedLoadReceipt => 'No se pudo cargar el tique';

  @override
  String get expenseDetailReceipt => 'Tique';

  @override
  String get expenseDetailView => 'Ver';

  @override
  String get expenseDetailNotSplitYet => 'Este gasto aún no está repartido.';

  @override
  String get expenseDetailAddReceipt => 'Añadir foto del tique';

  @override
  String pinwallLinkedTo(String entity) {
    return 'Vinculado a $entity';
  }

  @override
  String get commonView => 'Ver';

  @override
  String get notificationsOpenList => 'Abrir lista';

  @override
  String get notificationsOpenChore => 'Abrir tarea';

  @override
  String get notificationsOpenMoney => 'Ver gastos';

  @override
  String get notificationsOpenRecipes => 'Abrir recetas';

  @override
  String get notificationsOpenHousehold => 'Abrir hogar';

  @override
  String get notificationChoreDueSoonTitle => 'Una tarea toca pronto';

  @override
  String notificationChoreDueSoonBody(String choreName) {
    return '$choreName toca pronto';
  }

  @override
  String get notificationChoreDueTodayTitle => 'Tu tarea de hoy';

  @override
  String notificationChoreDueTodayBody(String choreName) {
    return '$choreName';
  }

  @override
  String get notificationChoreOverdueTitle => 'Tarea atrasada';

  @override
  String notificationChoreOverdueBody(String choreName) {
    return '$choreName va con retraso';
  }

  @override
  String notificationListUpdatedTitle(String listName) {
    return '$listName actualizada';
  }

  @override
  String notificationListUpdatedManyBody(
      String actorName, num count, String listName, String groupName) {
    return '$actorName añadió $count artículos a $listName en $groupName.';
  }

  @override
  String get notificationExpenseCreatedTitle => 'Gasto añadido';

  @override
  String notificationExpenseCreatedBody(
      String actorName, String expenseName, String groupName) {
    return '$actorName añadió $expenseName en $groupName.';
  }

  @override
  String get notificationRecurringExpenseTitle => 'Gasto recurrente añadido';

  @override
  String notificationRecurringExpenseBody(String expenseName) {
    return 'Se añadió $expenseName.';
  }

  @override
  String get notificationSettlementRequestTitle => 'Un pago por confirmar';

  @override
  String notificationSettlementMemberLeftBody(
      String actorName, String otherName, String amount, String groupName) {
    return '$actorName dice que pagó $amount a $otherName en $groupName. $otherName se ha ido, así que puedes confirmarlo.';
  }

  @override
  String notificationSettlementConfirmedTitle(String actorName, String amount) {
    return '$actorName confirmó $amount';
  }

  @override
  String get notificationSettlementConfirmedBody =>
      'El pago ya cuenta y vuestros saldos están al día.';

  @override
  String notificationSettlementDeclinedTitle(String actorName, String amount) {
    return '$actorName no confirmó $amount';
  }

  @override
  String notificationSettlementDeclinedBody(String actorName) {
    return 'El pago no cuenta y tu saldo sigue como estaba. Pregunta a $actorName o regístralo de nuevo.';
  }

  @override
  String get notificationMealPlanTitle => 'Plan de comidas actualizado';

  @override
  String notificationMealPlanBody(String actorName, String groupName) {
    return '$actorName actualizó el plan de comidas de $groupName.';
  }

  @override
  String notificationMealPlanDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName hizo $count cambios en el plan de comidas de $groupName.';
  }

  @override
  String notificationMealPlanDigestNamesBody(
      String actorName, num count, String groupName, String itemNames) {
    return '$actorName hizo $count cambios en el plan de comidas de $groupName: $itemNames';
  }

  @override
  String get notificationExpensesDigestTitle => 'Gastos añadidos';

  @override
  String notificationExpensesDigestBody(
      String actorName, num count, String groupName) {
    return '$actorName añadió $count gastos en $groupName.';
  }

  @override
  String notificationListAddedTitle(String actorName, String listName) {
    return 'Nuevo en $listName, de $actorName';
  }

  @override
  String notificationListAddedSeveralTitle(
      String actorName, int others, String listName) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others personas más',
      one: 'otra persona',
    );
    return 'Nuevo en $listName, de $actorName y $_temp0';
  }

  @override
  String notificationExpenseNewTitle(String actorName, String expenseName) {
    return '$actorName añadió $expenseName';
  }

  @override
  String notificationExpensePaidTitle(
      String payerName, String amount, String expenseName) {
    return '$payerName pagó $amount por $expenseName';
  }

  @override
  String notificationExpenseShareBody(String share) {
    return 'Tu parte: $share.';
  }

  @override
  String notificationExpenseYouPaidBody(String amount, String owed) {
    return 'Pagaste $amount y te deben $owed.';
  }

  @override
  String notificationExpensesNewTitle(String actorName, int count) {
    return '$actorName añadió $count gastos';
  }

  @override
  String notificationExpensesShareBody(String share, String expenseNames) {
    return 'Tu parte es $share: $expenseNames';
  }

  @override
  String notificationBillTitle(String expenseName) {
    return '$expenseName vence hoy';
  }

  @override
  String notificationBillShareBody(
      String payerName, String amount, String share) {
    return '$payerName paga $amount. Tu parte de $share ya está en el saldo.';
  }

  @override
  String notificationBillYouPayBody(String amount, String owed) {
    return 'Tú pagas $amount. Los $owed de los demás ya están en el saldo.';
  }

  @override
  String notificationSettlementPaidYouTitle(String actorName, String amount) {
    return '¿Te pagó $actorName $amount?';
  }

  @override
  String notificationSettlementYouPaidTitle(String actorName, String amount) {
    return '¿Le pagaste $amount a $actorName?';
  }

  @override
  String get notificationSettlementAskBody =>
      'Confírmalo y vuestros saldos quedan al día.';

  @override
  String notificationMealsTitle(String actorName) {
    return '$actorName cambió el plan de comidas';
  }

  @override
  String notificationMemberJoinedTitle(String actorName, String groupName) {
    return '$actorName ya está en $groupName';
  }

  @override
  String get notificationMemberJoinedBody =>
      'Desde ahora veis lo que añade cada persona.';

  @override
  String get notificationWeeklyDigestTitle => 'Resumen semanal';

  @override
  String notificationWeeklyDigestBody(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tu hogar tuvo $count actividades esta semana',
      one: 'Tu hogar tuvo $count actividad esta semana',
      zero: 'No hubo actividad en el hogar esta semana',
    );
    return '$_temp0';
  }

  @override
  String notificationWeeklyDigestGroupBody(String groupName, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$groupName tuvo $count actividades esta semana',
      one: '$groupName tuvo 1 actividad esta semana',
      zero: 'No hubo actividad en $groupName esta semana',
    );
    return '$_temp0';
  }

  @override
  String get notificationPinwallReminderTitle => 'Recordatorio';

  @override
  String get notificationListReminderTitle => 'Recordatorio de lista';

  @override
  String notificationListReminderBody(String listName, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$listName · $count artículos pendientes',
      one: '$listName · $count artículo pendiente',
      zero: '$listName',
    );
    return '$_temp0';
  }

  @override
  String get listReminderMenuSet => 'Poner recordatorio';

  @override
  String get listReminderMenuChange => 'Cambiar recordatorio';

  @override
  String get listReminderMenuClear => 'Quitar recordatorio';

  @override
  String listReminderSaved(String label) {
    return 'Recordatorio puesto para $label.';
  }

  @override
  String get listReminderCleared => 'Recordatorio quitado.';

  @override
  String get listReminderCouldNotSave =>
      'No se pudo guardar el recordatorio. Inténtalo de nuevo.';

  @override
  String get commonPhoto => 'Foto';

  @override
  String cookModeTimerSeconds(String seconds) {
    return '$seconds s';
  }

  @override
  String cookModeTimerMinutes(String minutes) {
    return '$minutes min';
  }

  @override
  String cookModeTimerHours(String hours) {
    return '$hours h';
  }

  @override
  String cookModeTimerHoursMinutes(String hours, String minutes) {
    return '$hours h $minutes min';
  }

  @override
  String cookModeTimerRange(String low, String high) {
    return '$low–$high';
  }

  @override
  String cookModeTimerGlance(int step, String time) {
    return 'P$step · $time';
  }

  @override
  String cookModeTimerStart(String label) {
    return 'Temporizador: $label. Toca para iniciar';
  }

  @override
  String get errorServerHiccup =>
      'Fallo del servidor. Inténtalo de nuevo en un momento.';

  @override
  String get errorWifiSignIn =>
      'Puede que esta red te pida iniciar sesión primero. Abre cualquier página web para hacerlo y vuelve a intentarlo.';

  @override
  String get errorConflict =>
      'Otra persona lo ha cambiado. Actualiza e inténtalo de nuevo.';

  @override
  String get errorNotFound => 'No se encuentra. Puede que se haya eliminado.';

  @override
  String get errorNoPermission => 'No tienes permiso para esto.';

  @override
  String get errorInviteCodeInvalid =>
      'Ese código de invitación no funciona. Revísalo y vuelve a intentarlo.';

  @override
  String get errorSignInAgain => 'Inicia sesión de nuevo.';

  @override
  String get errorGenericRetry => 'Algo salió mal. Inténtalo de nuevo.';

  @override
  String get syncErrorRejected => 'El servidor no aceptó este cambio.';

  @override
  String commonNamesAnd(String names, String last) {
    return '$names y $last';
  }

  @override
  String get errorCheckInput =>
      'Algo no está bien. Revísalo y vuelve a intentarlo.';

  @override
  String get errorTooManyTries =>
      'Demasiados intentos. Espera un momento y vuelve a intentarlo.';

  @override
  String get errorManyFromHere =>
      'Muchas personas han empezado desde esta red. Prueba con otra (datos móviles o wifi) o inténtalo más tarde.';

  @override
  String get errorWrongEmailOrPassword =>
      'El correo y la contraseña no coinciden.';

  @override
  String get errorEmailInvalid => 'Esa dirección de correo no parece correcta.';

  @override
  String get errorCurrentPasswordWrong =>
      'Tu contraseña actual no es correcta.';

  @override
  String get errorInviteInvalid =>
      'Ese código de invitación no funciona. Revísalo o pide uno nuevo.';

  @override
  String get errorAlreadyMember => 'Ya formas parte de este hogar.';

  @override
  String get errorHouseholdFull =>
      'Este hogar está completo. Cuando alguien del hogar tenga Premium, podrán unirse más personas.';

  @override
  String get householdRoleAdmin => 'Administrador';

  @override
  String get householdRoleMember => 'Miembro';

  @override
  String get errorLeaveLastMember =>
      'No hay nadie más en este hogar. Bórralo en lugar de salir.';

  @override
  String get errorLastAdmin => 'Un hogar necesita al menos un admin.';

  @override
  String get errorCurrencyLocked =>
      'La moneda solo puede cambiar antes del primer gasto o pago.';

  @override
  String get errorAccountInactive => 'Esta cuenta ya no está activa.';

  @override
  String get errorGuestsDisabled =>
      'Este servidor no permite cuentas de invitado.';

  @override
  String get errorPasswordSignInDisabled =>
      'Este servidor no permite iniciar sesión con correo y contraseña.';

  @override
  String get createListTodoDesc =>
      'Una lista de tareas sencilla para lo que hay que hacer.';

  @override
  String get createListCustomDesc =>
      'Una lista flexible para todo lo que no encaje.';

  @override
  String get createListHouseholdLabel => 'Hogar';

  @override
  String get createListNoHousehold => 'No hay ningún hogar disponible.';

  @override
  String get authOnboardingCodeHint => 'p. ej. SUNNY-TACO-…';

  @override
  String get sheetJoinCodeExample => 'SUNNY-TACO-X7WM2K9PQ6R8S';

  @override
  String get inviteQrUnavailable => 'QR no disponible';

  @override
  String expenseCreationSplitAssignedOf(String assigned, String total) {
    return '$assigned de $total';
  }

  @override
  String expenseCreationSplitAmountsNegative(String assigned) {
    return '$assigned · los importes no pueden ser negativos';
  }

  @override
  String expenseCreationSplitLeftToAssign(String assigned, String remaining) {
    return '$assigned · $remaining por asignar';
  }

  @override
  String get expenseCreationSplitTooSmall =>
      'Demasiado poco para repartirlo entre estas personas';

  @override
  String expenseCreationSplitOver(String assigned, String over) {
    return '$assigned · $over de más';
  }

  @override
  String expenseCreationSplitPercentRange(String sum) {
    return '$sum % asignado · cada parte debe estar entre 0 y 100 %';
  }

  @override
  String expenseCreationSplitPercentOf100(String sum) {
    return '$sum % de 100 %';
  }

  @override
  String expenseCreationSplitSharesPerShare(num count, String perShare) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count partes · $perShare por parte',
      one: '$count parte · $perShare por parte',
    );
    return '$_temp0';
  }

  @override
  String expenseCreationSplitEach(String amount) {
    return '$amount cada uno';
  }

  @override
  String expenseCreationSplitApproxEach(String amount) {
    return '≈ $amount cada uno';
  }

  @override
  String expenseCreationRemoveFromSplit(String name) {
    return 'Quitar $name del reparto';
  }

  @override
  String expenseCreationAddToSplit(String name) {
    return 'Añadir $name al reparto';
  }

  @override
  String get expenseDetailCouldNotLoadSplits => 'No se pudo cargar el reparto.';

  @override
  String get expenseDetailCouldNotLoadReceipts =>
      'No se pudieron cargar los tiques.';

  @override
  String get expenseDetailCouldNotRemoveReceipt =>
      'No se pudo quitar el tique.';

  @override
  String get expenseDetailRemoving => 'Quitando…';

  @override
  String get recipeAddToListTargetList => 'Lista';

  @override
  String get recipeAddToListNoIngredients => 'Sin ingredientes';

  @override
  String get recipeAddToListNoIngredientsDesc =>
      'Esta receta no tiene ingredientes reconocidos';

  @override
  String recipeAddToListNoteFrom(String title) {
    return 'De la receta: $title';
  }

  @override
  String recipeAddToListRemoveFromSelection(String name) {
    return 'Quitar $name de la selección';
  }

  @override
  String recipeAddToListAddToSelection(String name) {
    return 'Añadir $name a la selección';
  }

  @override
  String get pinwallCouldNotLoad => 'No se pudo cargar el tablón.';

  @override
  String get aisleOther => 'Otros';

  @override
  String hubHouseholdsCurrent(String name) {
    return 'Hogares, actual: $name';
  }

  @override
  String recipeDetailStepCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pasos',
      one: '$count paso',
    );
    return '$_temp0';
  }

  @override
  String get currencyUsd => 'USD - Dólar estadounidense';

  @override
  String get currencyEur => 'EUR - Euro';

  @override
  String get currencyGbp => 'GBP - Libra esterlina';

  @override
  String get currencyJpy => 'JPY - Yen japonés';

  @override
  String get currencyCad => 'CAD - Dólar canadiense';

  @override
  String get currencyAud => 'AUD - Dólar australiano';

  @override
  String get currencyChf => 'CHF - Franco suizo';

  @override
  String get currencySek => 'SEK - Corona sueca';

  @override
  String get currencyNok => 'NOK - Corona noruega';

  @override
  String get currencyDkk => 'DKK - Corona danesa';

  @override
  String get currencyPln => 'PLN - Złoty polaco';

  @override
  String get currencyCzk => 'CZK - Corona checa';

  @override
  String get currencyHuf => 'HUF - Florín húngaro';

  @override
  String restockEveryDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cada $count días más o menos',
      one: 'Casi cada día',
    );
    return '$_temp0';
  }

  @override
  String restockEveryWeeks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cada $count semanas más o menos',
      one: 'Cada semana más o menos',
    );
    return '$_temp0';
  }

  @override
  String restockEveryMonths(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cada $count meses más o menos',
      one: 'Cada mes más o menos',
    );
    return '$_temp0';
  }

  @override
  String restockReasonRhythm(String rhythm, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$rhythm, última compra hace $days días',
      one: '$rhythm, última compra ayer',
      zero: '$rhythm, comprado hoy',
    );
    return '$_temp0';
  }

  @override
  String get restockReasonLastYear => 'Comprado por estas fechas el año pasado';

  @override
  String get restockReasonGoesWith => 'Va con esta lista';

  @override
  String get householdStorageTitle => 'Almacenamiento del hogar';

  @override
  String householdStorageUsedOf(String used, String limit) {
    return '$used de $limit usados';
  }

  @override
  String householdStorageUsedUnlimited(String used) {
    return '$used usados · sin límite';
  }

  @override
  String householdStoragePending(String pending) {
    return 'Hay $pending reservados para subidas en curso.';
  }

  @override
  String get householdStorageProgressLabel => 'Almacenamiento del hogar usado';

  @override
  String get accountSendFeedback => 'Enviar comentarios';

  @override
  String get feedbackSheetTitle => 'Enviar comentarios';

  @override
  String get feedbackSheetIntro =>
      'Pide una función, informa de un error o dinos qué podría funcionar mejor. Leemos todos los mensajes.';

  @override
  String get feedbackFieldLabel => 'Tu mensaje';

  @override
  String get feedbackFieldHint => 'Me gustaría que mitlist pudiera…';

  @override
  String get feedbackSend => 'Enviar';

  @override
  String get feedbackSending => 'Enviando…';

  @override
  String get feedbackSent => 'Gracias. Tu mensaje se ha enviado.';

  @override
  String get feedbackEmpty => 'Escribe primero un mensaje breve.';

  @override
  String get feedbackFailed =>
      'No se pudo enviar tu solicitud ahora mismo. Inténtalo de nuevo más tarde.';

  @override
  String get accountTipsEmailsTitle => 'Consejos por correo';

  @override
  String get accountTipsEmailsDescription =>
      'Unos pocos correos en tus primeras semanas para sacarle más partido a mitlist. Los correos de la cuenta llegan de todos modos.';

  @override
  String get accountOcrTrainingTitle =>
      'Mejorar la lectura de letra a mano sin conexión';

  @override
  String get accountOcrTrainingDescription =>
      'Los recortes de líneas revisados manualmente permanecen en este dispositivo hasta que los exportes o elimines. No se sube nada.';

  @override
  String get accountOcrTrainingExport => 'Exportar datos de entrenamiento OCR';

  @override
  String accountOcrTrainingSamples(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count líneas corregidas',
      one: '$count línea corregida',
      zero: 'Ninguna línea corregida',
    );
    return '$_temp0';
  }

  @override
  String get accountOcrTrainingClear => 'Eliminar datos de entrenamiento OCR';

  @override
  String get accountOcrTrainingExportEmpty =>
      'Todavía no hay líneas OCR corregidas para exportar.';

  @override
  String get accountOcrTrainingClearTitle =>
      '¿Eliminar los datos de entrenamiento OCR?';

  @override
  String get accountOcrTrainingClearBody =>
      'Se eliminarán para siempre todos los recortes de líneas guardados en este dispositivo.';

  @override
  String get billingCoversOneHousehold =>
      'Premium se aplica a un solo hogar. Tú eliges cuál y puedes cambiarlo cuando quieras.';

  @override
  String billingCoveredBy(String name) {
    return 'Premium en este hogar, pagado por $name.';
  }

  @override
  String get billingPremiumActive => 'Premium está activo aquí';

  @override
  String get billingMoveHereTitle => 'Pasa tu premium a este hogar';

  @override
  String get billingMoveHereBody =>
      'Ya tienes premium en otro hogar. Pásalo aquí en vez de pagar dos veces: el otro hogar conserva a todos sus miembros, pero no podrá añadir más.';

  @override
  String get billingMoveHereAction => 'Pasar premium aquí';

  @override
  String get billingMoved => 'Premium ya cubre este hogar.';

  @override
  String get billingMoveFailed =>
      'No se pudo pasar tu premium a este hogar. Inténtalo de nuevo.';

  @override
  String get billingMonthly => 'Mensual';

  @override
  String get billingYearly => 'Anual';

  @override
  String get billingYearlyBadge => 'Mejor precio';

  @override
  String get billingSubscribe => 'Hazte premium';

  @override
  String get billingOpeningCheckout => 'Abriendo el pago…';

  @override
  String get premiumCannotBuyHere =>
      'Premium no se puede comprar en esta app en este dispositivo. Consíguelo en mitlist en la web, o pide a quien paga premium que lo mueva a este hogar.';

  @override
  String get iapNothingToRestore =>
      'No hay compras que restaurar para esta cuenta de la tienda.';

  @override
  String get billingCheckoutFailed =>
      'No se pudo iniciar el pago. Inténtalo de nuevo.';

  @override
  String get billingManage => 'Gestionar suscripción';

  @override
  String get billingPortalFailed =>
      'No se pudo abrir el portal de facturación.';

  @override
  String get billingReturnHint =>
      'Termina en el navegador y vuelve: premium se activa automáticamente.';

  @override
  String get billingProcessing => 'Procesando tu compra…';

  @override
  String get billingRestore => 'Restaurar compras';

  @override
  String get billingAutoRenewDisclosure =>
      'El pago se carga a tu cuenta de la tienda. La suscripción se renueva automáticamente salvo que se cancele al menos 24 horas antes de que termine el periodo actual. Gestiónala o cancélala en tu cuenta de App Store o Google Play.';

  @override
  String get billingPurchased => 'Premium está activo. Gracias.';

  @override
  String get billingAccountCardTitle => 'Premium';

  @override
  String billingAccountCardFree(num limit) {
    return 'Estás en el plan gratuito. Los hogares de hasta $limit personas son gratis.';
  }

  @override
  String billingAccountCardActive(String household) {
    return 'Premium está activo en $household.';
  }

  @override
  String get billingAccountCardUnassigned =>
      'Premium está activo, pero aún no está asignado a ningún hogar.';

  @override
  String billingRenewsOn(String date) {
    return 'Se renueva el $date';
  }

  @override
  String billingEndsOn(String date) {
    return 'Termina el $date';
  }

  @override
  String billingMemberUsage(num count, num limit) {
    return '$count de $limit plazas gratuitas usadas';
  }

  @override
  String get billingUnlimitedMembers => 'Miembros ilimitados';

  @override
  String get premiumSeatsEyebrow => 'Tu hogar';

  @override
  String get premiumSeatsHeadline => 'Sitio para una persona más';

  @override
  String premiumSeatsBody(int limit) {
    return 'Los hogares de hasta $limit personas son gratis. Premium abre el siguiente sitio y todos los que vengan después, y cubre a todos los de aquí, no solo a quien paga.';
  }

  @override
  String get premiumSeatsOpenPlace => 'Sitio libre';

  @override
  String get premiumListsEyebrow => 'Listas';

  @override
  String get premiumListsHeadline => 'Nadie compra la leche dos veces';

  @override
  String get premiumListsBody =>
      'Una lista para todos. Marcas algo y queda hecho para todo el hogar a la vez, también para la persona que quieres añadir.';

  @override
  String get premiumMoneyEyebrow => 'Dinero';

  @override
  String get premiumMoneyHeadline => 'Una persona más, una parte más pequeña';

  @override
  String get premiumMoneyBody =>
      'Quita un nombre del reparto y mira cómo sube la parte de los demás. Eso es lo que vale una persona más, cada semana.';

  @override
  String get premiumMoneyExpense => 'La compra grande';

  @override
  String premiumMoneySplitLine(int ways, String each) {
    return '$ways partes · $each cada uno';
  }

  @override
  String get premiumChoresEyebrow => 'Tareas';

  @override
  String get premiumChoresHeadline => 'Te toca menos a menudo';

  @override
  String premiumChoresBody(int count) {
    return 'Los turnos se reparten entre todos los que seáis. Marca una tarea para pasarla: con $count personas, tu nombre queda a $count turnos.';
  }

  @override
  String premiumChoresTurnEvery(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Vuelve a ti en $count turnos',
      one: 'Vuelve a ti en $count turno',
    );
    return '$_temp0';
  }

  @override
  String get premiumPlanEyebrow => 'Premium';

  @override
  String get premiumPlanHeadline => 'Abre tu hogar a más gente';

  @override
  String get premiumSeeThePlan => 'Ver el plan';

  @override
  String listDetailItemRestored(String name) {
    return '$name vuelve a la lista';
  }

  @override
  String listDetailItemAlreadyOnList(String name) {
    return '$name ya está en la lista';
  }

  @override
  String scanAllAlreadyOnList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Los $count artículos ya están en la lista',
      one: 'Ese artículo ya está en la lista',
    );
    return '$_temp0';
  }

  @override
  String get composerSuggestionCheckedOff => 'Marcado';

  @override
  String get composerSuggestionOnList => 'En la lista';

  @override
  String get featureBoardTitle => 'Tablero de funciones';

  @override
  String get featureBoardBannerTitle => '¿Qué deberíamos crear después?';

  @override
  String get featureBoardBannerBody =>
      'Consulta en qué trabajamos, propón ideas y vota las funciones que más te importan.';

  @override
  String get featureBoardBannerAction => 'Abrir tablero';

  @override
  String get featureBoardAdd => 'Añadir una solicitud';

  @override
  String get featureBoardIntroTitle => 'Creado con tus ideas';

  @override
  String get featureBoardIntroBody =>
      'Vota las ideas que más quieres, informa de lo que falla y sigue en qué estamos trabajando.';

  @override
  String get featureBoardLoadFailed => 'No se pudo cargar el tablero';

  @override
  String get featureBoardTryAgain =>
      'Comprueba tu conexión e inténtalo de nuevo.';

  @override
  String get featureBoardNoFeaturesTitle => 'Todavía no hay ideas';

  @override
  String get featureBoardNoFeaturesBody =>
      'Sé la primera persona en proponer algo que mejore mitlist.';

  @override
  String get featureBoardNewTitle => 'Nueva solicitud';

  @override
  String get featureBoardNewIntro =>
      'Describe una mejora que otros hogares también puedan votar.';

  @override
  String get featureBoardTitleLabel => 'Título de la función';

  @override
  String get featureBoardTitleHint =>
      'Plantillas de listas de la compra compartidas';

  @override
  String get featureBoardDescriptionLabel => '¿Por qué sería útil? (opcional)';

  @override
  String get featureBoardDescriptionHint => 'Cuéntanos cómo la usarías…';

  @override
  String get featureBoardEmpty => 'Añade un título breve para tu idea.';

  @override
  String get featureBoardSubmit => 'Añadir al tablero';

  @override
  String get featureBoardSubmitting => 'Añadiendo…';

  @override
  String get featureBoardCreated => 'Tu idea ya está en el tablero.';

  @override
  String get featureBoardFailed =>
      'No se pudo actualizar el tablero. Inténtalo de nuevo.';

  @override
  String get featureBoardInProgress => 'En curso';

  @override
  String get featureBoardShipped => 'Disponible';

  @override
  String get featureBoardUpvote => 'Votar función';

  @override
  String get featureBoardRemoveUpvote => 'Quitar voto';

  @override
  String featureBoardVotes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count votos',
      one: '$count voto',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardUnderReview => 'En revisión';

  @override
  String get featureBoardFilterAll => 'Todo';

  @override
  String get featureBoardFilterFeatures => 'Funciones';

  @override
  String get featureBoardFilterBugs => 'Errores';

  @override
  String get featureBoardSortTop => 'Populares';

  @override
  String get featureBoardSortNew => 'Recientes';

  @override
  String get featureBoardAllShippedTitle =>
      'Todo lo de aquí ya está disponible';

  @override
  String get featureBoardAllShippedBody =>
      'Ahora mismo no hay nada abierto. Mira lo que ya está disponible o sugiere algo nuevo.';

  @override
  String get featureBoardShowShipped => 'Mostrar disponibles';

  @override
  String get featureBoardKindLabel => '¿Qué es?';

  @override
  String get featureBoardKindFeature => 'Propuesta de función';

  @override
  String get featureBoardKindBug => 'Informe de error';

  @override
  String get featureBoardBugChip => 'Error';

  @override
  String get featureBoardNewBugIntro =>
      'Cuéntanos qué falla. Quien tenga el mismo problema podrá votarlo.';

  @override
  String get featureBoardBugTitleLabel => '¿Qué ha fallado?';

  @override
  String get featureBoardBugTitleHint =>
      'Los totales no cuadran tras repartir un gasto';

  @override
  String get featureBoardBugDescriptionLabel =>
      'Pasos para reproducirlo (opcional)';

  @override
  String get featureBoardBugDescriptionHint =>
      '¿Qué hiciste y qué pasó en su lugar?';

  @override
  String get featureBoardBugEmpty => 'Añade un resumen breve del error.';

  @override
  String get featureBoardBugCreated =>
      'Gracias, tu informe está en el tablero.';

  @override
  String featureBoardComments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count comentarios',
      one: '$count comentario',
      zero: 'Sin comentarios',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardCommentsHeading => 'Conversación';

  @override
  String get featureBoardTeamBadge => 'equipo de mitlist';

  @override
  String get featureBoardYou => 'Tú';

  @override
  String get featureBoardAnonymous => 'Un usuario de mitlist';

  @override
  String get featureBoardCommentHint => 'Añade un comentario…';

  @override
  String get featureBoardCommentSend => 'Publicar comentario';

  @override
  String get featureBoardCommentFailed =>
      'No se pudo publicar tu comentario. Inténtalo de nuevo.';

  @override
  String get featureBoardNoComments =>
      'Aún no hay comentarios. ¿Tienes una pregunta o un caso de uso? Empieza la conversación.';

  @override
  String get featureBoardDetailLoadFailed => 'No se pudo cargar esta solicitud';

  @override
  String get featureBoardTimeJustNow => 'Ahora mismo';

  @override
  String featureBoardTimeMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'hace $count min',
      one: 'hace $count min',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'hace $count horas',
      one: 'hace $count hora',
    );
    return '$_temp0';
  }

  @override
  String featureBoardTimeDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'hace $count días',
      one: 'Ayer',
    );
    return '$_temp0';
  }

  @override
  String get featureBoardStatusInProgressHint =>
      'Estamos trabajando en ello ahora mismo.';

  @override
  String get featureBoardStatusUnderReviewHint =>
      'Lo hemos visto y lo estamos valorando. Los votos y comentarios ayudan.';

  @override
  String get featureBoardStatusShippedHint =>
      'Ya está disponible. Actualiza la app si aún no lo ves.';

  @override
  String get weeklySummaryTitle => 'Resumen de la semana';

  @override
  String get weeklySummaryOpenHousehold => 'Abrir hogar';

  @override
  String get weeklySummaryEmptyTitle => 'Una semana tranquila';

  @override
  String get weeklySummaryEmptyBody =>
      'No se registró nada en los últimos siete días. Añade algo y aparecerá aquí la semana que viene.';

  @override
  String get weeklySummaryLoadFailed => 'No se pudo cargar tu semana';

  @override
  String get weeklySummaryTryAgain =>
      'Comprueba tu conexión e inténtalo de nuevo.';

  @override
  String recipeCreationSharedWithHousehold(String name) {
    return 'Todos en $name pueden encontrar y usar esta receta.';
  }

  @override
  String get recipeCreationNoHousehold =>
      'Únete a un hogar para compartir recetas con quienes cocinas.';

  @override
  String get recipeDetailShareTooltip => 'Compartir receta';

  @override
  String recipeShareText(String title, String url) {
    return 'Cocina $title conmigo en mitlist: $url';
  }

  @override
  String get sharedRecipeTitle => 'Receta compartida';

  @override
  String sharedRecipeBy(String author) {
    return 'de $author';
  }

  @override
  String get sharedRecipeSavePersonal => 'Añadir a mi cocina';

  @override
  String sharedRecipeSaveHousehold(String name) {
    return 'Añadir a la cocina de $name';
  }

  @override
  String get sharedRecipeSaved => 'Receta guardada';

  @override
  String get sharedRecipeSignInToSave =>
      'Inicia sesión para guardar esta receta';

  @override
  String get sharedRecipeNotFoundTitle => 'Este enlace ya no funciona';

  @override
  String get sharedRecipeNotFoundBody =>
      'Puede que quien lo compartió haya desactivado el enlace. Pídele uno nuevo.';

  @override
  String get sharedRecipeGetAppTitle => 'Cocina esto en mitlist';

  @override
  String get sharedRecipeGetAppBody =>
      'Descarga la app para guardar recetas, planificar comidas y preparar la lista de la compra con tu hogar.';

  @override
  String get recipeQuickCookbooks => 'Recetarios';

  @override
  String recipeQuickCookbooksDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recetarios',
      one: '$count recetario',
      zero: 'Agrupa tus recetas',
    );
    return '$_temp0';
  }

  @override
  String get recipeQuickMealPlan => 'Plan de comidas';

  @override
  String recipeQuickMealPlanDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count comidas esta semana',
      one: '$count comida esta semana',
      zero: 'Planifica la semana',
    );
    return '$_temp0';
  }

  @override
  String recipeSortChip(String label) {
    return 'Orden: $label';
  }

  @override
  String get recipeFiltersClear => 'Borrar filtros';

  @override
  String get cookbooksShareWithHousehold => 'Compartir con el hogar';

  @override
  String cookbooksShareWithHouseholdDesc(String name) {
    return 'Todos en $name pueden ver este recetario y añadirle recetas.';
  }

  @override
  String get cookbooksPersonalDesc => 'Solo tú puedes ver este recetario.';

  @override
  String get cookbooksEditSheetTitle => 'Editar recetario';

  @override
  String get cookbooksEdit => 'Editar';

  @override
  String get cookbookAddRecipesSearchHint => 'Buscar recetas';

  @override
  String cookbookAddRecipesSubmit(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Añadir $count recetas',
      one: 'Añadir $count receta',
      zero: 'Selecciona recetas',
    );
    return '$_temp0';
  }

  @override
  String get cookbookAddRecipesNoMatch => 'Ninguna receta coincide';

  @override
  String get cookbookAddRecipesAlreadyIn => 'Ya está en este recetario';

  @override
  String get cookbookDetailPersonal => 'Recetario personal';

  @override
  String get recipeDetailAddToCookbook => 'Añadir a un recetario';

  @override
  String get recipeAddToCookbookEmptyTitle => 'Aún no hay recetarios';

  @override
  String get recipeAddToCookbookEmptyDesc =>
      'Crea un recetario para empezar a agrupar recetas.';

  @override
  String get recipeAddToCookbookNewName => 'Nombre del nuevo recetario';

  @override
  String recipeAddedToCookbook(String name) {
    return 'Añadida a $name';
  }

  @override
  String get recipeAddToCookbookFailed => 'No se pudo añadir al recetario';

  @override
  String get sharedRecipeOpenInApp => 'Abrir en mitlist';

  @override
  String get openInAppButton => 'Abrir en mitlist';

  @override
  String get recipeShareCopied => 'Enlace copiado';

  @override
  String recipeShareSubject(String title) {
    return '$title en mitlist';
  }

  @override
  String get welcomeGetStarted => 'Empezar';

  @override
  String get welcomeHaveAccount => 'Ya tengo una cuenta';

  @override
  String get tourSkip => 'Saltar';

  @override
  String get tourNext => 'Siguiente';

  @override
  String get tourBack => 'Atrás';

  @override
  String tourStepOf(int step, int total) {
    return 'Paso $step de $total';
  }

  @override
  String get tourSampleTag => 'Ejemplo';

  @override
  String tourListsAddedBy(String name) {
    return 'Lo añadió $name';
  }

  @override
  String get tourMoneyPaidByYou => 'pagado por ti';

  @override
  String get tourMoneySplitBetween => 'Repartido entre';

  @override
  String get tourChoresYourTurn => 'Te toca';

  @override
  String tourChoresTurnOf(String name) {
    return 'Le toca a $name';
  }

  @override
  String get tourSampleYou => 'Tú';

  @override
  String get tourSampleListName => 'Compra del fin de semana';

  @override
  String get tourSampleItemOatMilk => 'Leche de avena';

  @override
  String get tourSampleItemCoffeeBeans => 'Café en grano';

  @override
  String get tourSampleItemDishSoap => 'Lavavajillas';

  @override
  String get tourSampleChoreBins => 'Sacar la basura';

  @override
  String get tourSampleChoreBathroom => 'Limpiar el baño';

  @override
  String get premiumSampleItemBinBags => 'Bolsas de basura';

  @override
  String get premiumSampleItemWashingPowder => 'Detergente';

  @override
  String get premiumSampleChoreShop => 'Hacer la compra grande';

  @override
  String get supporterTitle => 'Pack de apoyo';

  @override
  String get supporterCardTitle => 'Apoya a mitlist';

  @override
  String get supporterCardBody =>
      'mitlist es gratis y lo seguirá siendo. Una aportación única ayuda a pagar los servidores, y a cambio te llevas un par de detalles.';

  @override
  String get supporterCardActiveBody =>
      'Apoyas a mitlist. Gracias por mantenerlo en marcha.';

  @override
  String get supporterBuy => 'Apoyar a mitlist';

  @override
  String supporterBuyWithPrice(String price) {
    return 'Apoyar a mitlist · $price';
  }

  @override
  String get supporterOnce => 'Pago único. Sin suscripción, nada que cancelar.';

  @override
  String get supporterPerkBadge =>
      'Una insignia de apoyo junto a tu nombre, visible para tu hogar';

  @override
  String get supporterPerkAccent => 'Colores de acento para hacer la app tuya';

  @override
  String get supporterPerkHosting =>
      'Paga los servidores en los que funciona el servicio alojado';

  @override
  String get supporterBadgeLabel => 'Apoya a mitlist';

  @override
  String get supporterPurchased => 'Ya apoyas a mitlist. Gracias.';

  @override
  String get supporterSheetHeadline => 'Mantén mitlist en marcha';

  @override
  String get accountAccent => 'Color de acento';

  @override
  String get accentClementine => 'Clementina';

  @override
  String get accentMoss => 'Musgo';

  @override
  String get accentSky => 'Cielo';

  @override
  String get accentBerry => 'Baya';

  @override
  String get accentViolet => 'Violeta';

  @override
  String get accentLockedHint =>
      'Los colores distintos de Clementina forman parte del pack de apoyo.';

  @override
  String get accentUnlock => 'Desbloquear con el pack de apoyo';

  @override
  String get pushPromptDeniedHint =>
      'Las notificaciones de mitlist están desactivadas. Puedes activarlas en los ajustes de tu teléfono.';

  @override
  String get pushPromptDeniedHintBrowser =>
      'Las notificaciones de mitlist están bloqueadas. Puedes permitirlas en los ajustes de tu navegador.';

  @override
  String get notifPrefBrowserCannot =>
      'Este navegador no puede mostrar notificaciones. En un iPhone o iPad, añade mitlist a la pantalla de inicio (Compartir y luego «Añadir a pantalla de inicio») y ábrelo desde ahí.';

  @override
  String get notifPrefDeviceOffTitle =>
      'Las notificaciones están desactivadas en este dispositivo';

  @override
  String get notifPrefDeviceOffBody =>
      'Los ajustes del hogar de abajo solo tendrán efecto cuando este dispositivo pueda mostrar notificaciones.';

  @override
  String get notifPrefDeviceOffAction => 'Activar';

  @override
  String get choreZoneAll => 'Todas las zonas';

  @override
  String get outboxOpAddItemAmount => 'Añadir más';

  @override
  String get outboxOpClearItems => 'Vaciar lista';

  @override
  String get outboxOpClearCheckedItems => 'Quitar artículos marcados';

  @override
  String get outboxOpLearn => 'Recordar una corrección';

  @override
  String get outboxOpRecordPurchase => 'Registrar compra';

  @override
  String get outboxOpCreateChore => 'Añadir tarea';

  @override
  String get outboxOpCreateSettlement => 'Registrar pago';

  @override
  String get outboxOpMovePinwallPost => 'Mover nota del tablón';

  @override
  String get outboxOpSetLanguage => 'Actualizar idioma de los correos';

  @override
  String get outboxOpCheckItem => 'Marcar';

  @override
  String get outboxOpUncheckItem => 'Desmarcar';

  @override
  String get outboxOpCreateList => 'Crear lista';

  @override
  String get outboxOpUpdateList => 'Editar lista';

  @override
  String get outboxOpArchiveList => 'Archivar lista';

  @override
  String get outboxOpDeleteList => 'Eliminar lista';

  @override
  String get outboxOpSetListReminder => 'Poner recordatorio de lista';

  @override
  String get outboxOpAddProduct => 'Añadir producto';

  @override
  String get outboxOpAddShoppingLocation => 'Añadir tienda';

  @override
  String get outboxOpUpdateChore => 'Editar tarea';

  @override
  String get outboxOpDeleteChore => 'Eliminar tarea';

  @override
  String get outboxOpAddSubtask => 'Añadir subtarea';

  @override
  String get outboxOpUpdateSubtask => 'Actualizar subtarea';

  @override
  String get outboxOpDeleteSubtask => 'Eliminar subtarea';

  @override
  String get outboxOpCreateRecurringExpense => 'Añadir gasto recurrente';

  @override
  String get outboxOpUpdateRecurringExpense => 'Actualizar gasto recurrente';

  @override
  String get outboxOpDeleteRecurringExpense => 'Eliminar gasto recurrente';

  @override
  String get outboxOpCancelSettlement => 'Cancelar pago';

  @override
  String get outboxOpConfirmSettlement => 'Confirmar pago';

  @override
  String get outboxOpDeclineSettlement => 'Rechazar pago';

  @override
  String get outboxOpAddMeal => 'Planificar comida';

  @override
  String get outboxOpUpdateMeal => 'Actualizar comida';

  @override
  String get outboxOpRemoveMeal => 'Quitar comida';

  @override
  String get outboxOpRecordCook => 'Marcar como cocinado';

  @override
  String get outboxOpUndoCook => 'Marcar como no cocinado';

  @override
  String get outboxOpCreateCookbook => 'Crear recetario';

  @override
  String get outboxOpUpdateCookbook => 'Editar recetario';

  @override
  String get outboxOpDeleteCookbook => 'Eliminar recetario';

  @override
  String get outboxOpAddToCookbook => 'Añadir al recetario';

  @override
  String get outboxOpRemoveFromCookbook => 'Quitar del recetario';

  @override
  String get outboxOpUpdateHousehold => 'Actualizar hogar';

  @override
  String get outboxOpUpdateProfile => 'Actualizar perfil';

  @override
  String get outboxOpMarkNotificationRead => 'Marcar notificación como leída';

  @override
  String get outboxOpMarkAllNotificationsRead => 'Marcar todas como leídas';

  @override
  String get outboxOpDeleteNotification => 'Eliminar notificación';

  @override
  String get outboxOpUpdateNotificationPreference =>
      'Actualizar ajuste de notificaciones';

  @override
  String get offlineBannerQueueHeading => 'Pendiente de sincronizar';

  @override
  String get offlineBannerQueueEmpty => 'Nada pendiente';

  @override
  String offlineBannerQueueMore(int count) {
    return 'y $count más';
  }

  @override
  String offlineBannerQueueAttempt(int count) {
    return 'intento $count';
  }

  @override
  String get shortcutAddItem => 'Añadir artículo';

  @override
  String get shortcutScan => 'Escanear';

  @override
  String get shortcutLogExpense => 'Registrar gasto';

  @override
  String get shortcutChoresToday => 'Tareas de hoy';

  @override
  String get hubStatsNothingOnYou => 'Nada pendiente';

  @override
  String hubBalanceYouOwe(String amount) {
    return 'Debes $amount';
  }

  @override
  String get hubBalanceSettledUp => 'Todo saldado';

  @override
  String get hubBalanceNoExpenses => 'Aún no hay gastos';

  @override
  String get hubBalanceYouOweLabel => 'Debes';

  @override
  String get hubBalanceOwedToYouLabel => 'Te deben';

  @override
  String hubStatsItemsLeft(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Quedan $count artículos',
      one: 'Queda $count artículo',
    );
    return '$_temp0';
  }

  @override
  String hubStatsItemsLeftLabel(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'artículos pendientes',
      one: 'artículo pendiente',
    );
    return '$_temp0';
  }

  @override
  String get hubStatsListsEmpty => 'Las listas están vacías';

  @override
  String settlementAlreadySettled(String name) {
    return '$name ya saldó';
  }

  @override
  String get settlementConfirming => 'Confirmando…';

  @override
  String get listItemClaimed => 'reservado';

  @override
  String get hubQuickAddScan => 'Escanear un tique o una lista';

  @override
  String get shoppingTripCreateList => 'Crear una lista de la compra';

  @override
  String get mealPlanAddRecipe => 'Añadir una receta';

  @override
  String get mealPlanImportRecipe => 'Importar desde un enlace';

  @override
  String get calendarLongPressHint =>
      'En la vista Mes, mantén pulsado un día para añadir algo en él.';

  @override
  String get emptyStateSuggestionsTitle => 'O empieza con una de estas';

  @override
  String choreGuessedFromName(String what) {
    return 'Por el nombre: $what';
  }

  @override
  String get choreEffortLabel => 'Esfuerzo';

  @override
  String get choreEffortQuick => 'Rápida';

  @override
  String get choreEffortMedium => 'Media';

  @override
  String get choreEffortBig => 'Grande';

  @override
  String choreMorePeople(int count) {
    return '$count más';
  }

  @override
  String get choreAwayMenu => 'Estaré fuera…';

  @override
  String get choreAwayPickerTitle => '¿Cuándo estarás fuera?';

  @override
  String get choreAwaySaved =>
      'Tus turnos mientras estés fuera pasan a los demás';

  @override
  String get choreAwayOffline => 'Conéctate a internet para guardarlo';

  @override
  String choreAwayYouUntil(String date) {
    return 'Estás fuera hasta el $date';
  }

  @override
  String choreAwayYouFrom(String start, String end) {
    return 'Estarás fuera del $start al $end';
  }

  @override
  String get choreAwayBack => 'Ya volví';

  @override
  String choreAwayOne(String name, String date) {
    return '$name está fuera hasta el $date';
  }

  @override
  String choreAwayMany(String names) {
    return 'Fuera: $names';
  }

  @override
  String get listSuggestionGroceries => 'Compra';

  @override
  String get listSuggestionSupplies => 'Cosas de casa';

  @override
  String get listSuggestionTodo => 'Pendientes';

  @override
  String get needsYouTitle => 'Te toca';

  @override
  String get needsYouKindChore => 'Tarea';

  @override
  String get needsYouKindMoney => 'Dinero';

  @override
  String get needsYouKindList => 'Lista';

  @override
  String get needsYouKindReminder => 'Recordatorio';

  @override
  String get needsYouDueToday => 'Toca hoy';

  @override
  String needsYouReminderAt(String time) {
    return 'Hoy a las $time';
  }

  @override
  String get needsYouSettle => 'Saldar';

  @override
  String get needsYouOpen => 'Abrir';

  @override
  String get needsYouAllCaughtUp => 'Todo al día';

  @override
  String get needsYouAllCaughtUpDesc => 'Ahora mismo no tienes nada pendiente.';

  @override
  String get needsYouLoadError => 'No se pudo cargar lo que te toca.';

  @override
  String authOnboardingCurrency(String code) {
    return 'Moneda: $code';
  }

  @override
  String authOnboardingNameSuggestion(String name) {
    return 'Casa de $name';
  }

  @override
  String get authOnboardingCurrencyChange => 'Cambiar';

  @override
  String get authOnboardingInviteLater => 'Más tarde';

  @override
  String get authShowPassword => 'Mostrar contraseña';

  @override
  String get authHidePassword => 'Ocultar contraseña';

  @override
  String get needsYouNothingYet => 'Aún no tienes nada pendiente';

  @override
  String get needsYouNothingYetDesc => 'Esto es lo que hay pendiente en casa.';

  @override
  String joinLandingOpen(String name) {
    return 'Abrir $name';
  }

  @override
  String welcomeInviteFrom(String name) {
    return '$name te ha invitado';
  }

  @override
  String welcomeInviteTo(String household, num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'a $household · $count personas',
      one: 'a $household · $count persona',
    );
    return '$_temp0';
  }

  @override
  String welcomeInviteJoin(String household) {
    return 'Únete a $household para compartir listas, tareas y dinero.';
  }

  @override
  String get welcomeInviteExpiredTitle => 'Esta invitación ha caducado';

  @override
  String get welcomeInviteExpiredBody =>
      'Pide a quien te la envió un enlace nuevo.';

  @override
  String welcomeInviteExpiredAsk(String name) {
    return 'Pídele a $name un enlace nuevo.';
  }

  @override
  String inviteLinkTitle(String name, String household) {
    return '$name te invita a $household';
  }

  @override
  String inviteLinkTitlePlain(String household) {
    return 'Invitación a $household';
  }

  @override
  String get inviteJoinNameLabel => 'Tu nombre';

  @override
  String get inviteJoinNameHint => 'Como te llaman en casa';

  @override
  String inviteJoinHousehold(String household) {
    return 'Unirse a $household';
  }

  @override
  String get inviteJoinGuestNote =>
      'Sin correo ni contraseña. Puedes añadirlos más tarde.';

  @override
  String activityMemberJoined(String when) {
    return 'Ahora en el hogar · $when';
  }

  @override
  String activityMemberRejoined(String when) {
    return 'De vuelta en el hogar · $when';
  }

  @override
  String activityMemberLeft(String when) {
    return 'Salida del hogar · $when';
  }

  @override
  String get appAreasTitle => 'Lo que usas';

  @override
  String get appAreasBody =>
      'Ocultar una parte no borra nada. Si alguien añade un gasto contigo o te toca una tarea, esa parte aparece igualmente.';

  @override
  String get appAreasAll => 'Todo';

  @override
  String get widgetsPageTitle => 'Widgets de la pantalla de inicio';

  @override
  String get widgetsPageAccountRowValue =>
      'La lista y las tareas de un vistazo';

  @override
  String get widgetsPageIntro =>
      'Consulta la lista de la compra y las tareas de hoy sin abrir la app, y márcalas directamente desde la pantalla de inicio.';

  @override
  String get widgetsPageStepsTitle => 'Cómo añadir un widget';

  @override
  String get widgetsPageIosStep1 =>
      'Mantén pulsado un espacio vacío de la pantalla de inicio y toca Editar y Añadir widget.';

  @override
  String get widgetsPageIosStep2 => 'Busca «mitlist».';

  @override
  String get widgetsPageIosStep3 =>
      'Elige un widget, desliza hasta el tamaño que quieras y toca Añadir widget.';

  @override
  String get widgetsPageIosStep4 =>
      'Para elegir el hogar o la lista, mantén pulsado el widget y toca Editar widget.';

  @override
  String get widgetsPageAndroidStep1 =>
      'Mantén pulsado un espacio vacío de la pantalla de inicio.';

  @override
  String get widgetsPageAndroidStep2 => 'Toca Widgets y busca mitlist.';

  @override
  String get widgetsPageAndroidStep3 =>
      'Mantén pulsado un widget y arrástralo adonde quieras.';

  @override
  String get widgetsPageAdd => 'Añadir a la pantalla de inicio';

  @override
  String get widgetsPageAdded => 'Añadido';

  @override
  String get widgetsPagePinFailed =>
      'Tu pantalla de inicio no ha podido añadirlo directamente. Sigue los pasos de abajo.';

  @override
  String get widgetsPageShoppingListName => 'Lista de la compra';

  @override
  String get widgetsPageShoppingListDesc =>
      'Marca artículos en la tienda y añade otros con +.';

  @override
  String get widgetsPageChoresName => 'Tareas de hoy';

  @override
  String get widgetsPageChoresDesc =>
      'Lo que toca hoy y a quién le toca. Marca una tarea como hecha con un toque.';

  @override
  String get widgetsPageQuickAddName => 'Añadir rápido';

  @override
  String get widgetsPageQuickAddDesc =>
      'Un toque para apuntar algo en la lista.';

  @override
  String get widgetsPageHouseholdName => 'El hogar hoy';

  @override
  String get widgetsPageHouseholdDesc =>
      'Las tareas de hoy, la lista de la compra y la cena de esta noche en un solo sitio.';

  @override
  String widgetsPagePreviewLabel(String name) {
    return 'Vista previa del widget $name';
  }

  @override
  String get widgetsPageSampleHousehold => 'Nuestra casa';

  @override
  String get widgetsPageSampleListName => 'Compra';

  @override
  String get widgetsPageSampleItem1 => 'Leche de avena';

  @override
  String get widgetsPageSampleItem2 => 'Plátanos';

  @override
  String get widgetsPageSampleItem3 => 'Café en grano';

  @override
  String get widgetsPageSampleItem4 => 'Arroz';

  @override
  String get widgetsPageSampleChore1 => 'Sacar la basura';

  @override
  String get widgetsPageSampleChore2 => 'Regar las plantas';

  @override
  String get widgetsPageSampleMeal => 'Esta noche: pasta al horno';

  @override
  String get widgetsPageSampleAddHint => 'Añadir a la lista';

  @override
  String get widgetsPageSampleAddTo => 'Añadir a';

  @override
  String widgetsPageSampleLeft(int count) {
    return 'Quedan $count';
  }

  @override
  String widgetsPageSampleDue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pendientes',
      one: '$count pendiente',
    );
    return '$_temp0';
  }

  @override
  String get widgetPromoHeadline =>
      'Tu lista de la compra, en la pantalla de inicio';

  @override
  String get widgetPromoBody =>
      'Marca cosas en la tienda sin abrir la app. Todos en casa lo ven al momento.';

  @override
  String get widgetPromoAdd => 'Añadir a la pantalla de inicio';

  @override
  String get widgetPromoShowMe => 'Enséñame cómo';

  @override
  String get widgetPromoNotNow => 'Ahora no';

  @override
  String get listUndoUndoTooltip => 'Deshacer';

  @override
  String get listUndoChangedElsewhere =>
      'Otra persona cambió esto, así que no se deshizo';

  @override
  String get listUndoRedoChangedElsewhere =>
      'Otra persona cambió esto, así que no se rehízo';

  @override
  String listUndoRestoredItems(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artículos restaurados',
      one: '$count artículo restaurado',
    );
    return '$_temp0';
  }

  @override
  String get listUndoCouldNotUndo => 'No se pudo deshacer. Inténtalo de nuevo.';

  @override
  String get listUndoCouldNotRedo => 'No se pudo rehacer. Inténtalo de nuevo.';

  @override
  String get listUndoOutboxRestoreItem => 'Restaurar artículo';

  @override
  String get calendarExternalBusy => 'Ocupado';

  @override
  String get calendarExternalAllDay => 'Todo el día';

  @override
  String calendarExternalTimeRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String calendarExternalFrom(String time) {
    return 'desde las $time';
  }

  @override
  String calendarExternalUntil(String time) {
    return 'hasta las $time';
  }

  @override
  String get calendarExternalFree => 'libre';

  @override
  String get calendarExternalYou => 'Tú';

  @override
  String get calendarExternalSomeone => 'Alguien del hogar';

  @override
  String calendarExternalSemantics(String person, String what, String when) {
    return '$person: $what, $when';
  }

  @override
  String calendarExternalSemanticsFree(
      String person, String what, String when) {
    return '$person: $what, $when, marcado como libre';
  }

  @override
  String calendarWhosAroundTitle(String day) {
    return 'Quién está · $day';
  }

  @override
  String get calendarWhosAroundAway => 'Fuera todo el día';

  @override
  String calendarWhosAroundBusy(String times) {
    return 'Ocupado $times';
  }

  @override
  String get calendarWhosAroundSelectDay => 'Ver quién está este día';

  @override
  String get calendarShareHintAction => 'Compartir mi calendario';

  @override
  String get sharedCalendarsTitle => 'Calendarios compartidos';

  @override
  String get sharedCalendarsAccountRowValue =>
      'Muestra al hogar cuándo estás ocupado';

  @override
  String get sharedCalendarsIntro =>
      'Conecta tus calendarios para que tu hogar vea cuándo estás ocupado o fuera. No se comparte nada hasta que lo elijas abajo para un hogar.';

  @override
  String get sharedCalendarsNoHouseholds =>
      'Únete a un hogar o crea uno para compartir un calendario.';

  @override
  String get sharedCalendarsEmpty => 'Aún no hay calendarios conectados.';

  @override
  String get sharedCalendarsKindThisPhone => 'En este teléfono';

  @override
  String get sharedCalendarsKindOtherPhone => 'En otro teléfono';

  @override
  String get sharedCalendarsKindLink => 'Enlace de calendario';

  @override
  String get sharedCalendarsSyncing => 'Sincronizando…';

  @override
  String get sharedCalendarsNeverSynced => 'Aún sin sincronizar';

  @override
  String sharedCalendarsSyncedAt(String time) {
    return 'Sincronizado $time';
  }

  @override
  String get sharedCalendarsSyncNow => 'Sincronizar ahora';

  @override
  String get sharedCalendarsSyncTooSoon =>
      'Ya está al día. Vuelve a intentarlo en un minuto.';

  @override
  String get sharedCalendarsSyncFailed =>
      'No se pudieron actualizar los calendarios de este teléfono. Lo intentaremos más tarde.';

  @override
  String get sharedCalendarsOtherPhoneNote =>
      'Se lee en otro teléfono. Tus elecciones se aplican al momento; sus eventos se actualizan cuando ese teléfono abre mitlist.';

  @override
  String get sharedCalendarsNoCalendars =>
      'Aún no se han encontrado calendarios.';

  @override
  String get sharedCalendarsUnnamed => 'Calendario';

  @override
  String get sharedCalendarsShareBusy => 'Solo ocupado';

  @override
  String get sharedCalendarsShareDetails => 'Con títulos';

  @override
  String get sharedCalendarsShareNone => 'Sin compartir';

  @override
  String sharedCalendarsExplainBusy(String household) {
    return '$household ve cuándo estás ocupado, nunca qué es.';
  }

  @override
  String sharedCalendarsExplainDetails(String household) {
    return '$household ve los títulos y horas de tus eventos. Los eventos marcados como privados se muestran solo como ocupado.';
  }

  @override
  String sharedCalendarsExplainNone(String household) {
    return '$household no ve nada de este calendario.';
  }

  @override
  String get sharedCalendarsAdd => 'Añadir un calendario';

  @override
  String get sharedCalendarsAddPhone => 'Calendarios de este teléfono';

  @override
  String get sharedCalendarsAddPhoneDesc =>
      'Todas las cuentas de este teléfono: Google, iCloud, Outlook y más. Se leen en el teléfono; solo sale lo que compartes.';

  @override
  String get sharedCalendarsAddLinkDesc =>
      'Pega un enlace iCal privado de Google, iCloud u Outlook. Funciona en todos los dispositivos.';

  @override
  String get sharedCalendarsAddedNotShared =>
      'Calendario añadido. Elige abajo qué ve cada hogar.';

  @override
  String get sharedCalendarsPhoneDefaultName => 'Este teléfono';

  @override
  String get sharedCalendarsPermissionDeniedTitle =>
      'El acceso al calendario está desactivado';

  @override
  String get sharedCalendarsPermissionDeniedBody =>
      'Para compartir calendarios de este teléfono, permite en Ajustes que mitlist lea tus calendarios. O añade un enlace de calendario.';

  @override
  String get sharedCalendarsPermissionRestricted =>
      'El acceso al calendario está bloqueado en este teléfono (por ejemplo, por Tiempo de uso o la gestión del dispositivo). Puedes añadir un enlace de calendario.';

  @override
  String get sharedCalendarsOpenSettings => 'Abrir Ajustes';

  @override
  String get sharedCalendarsRenameTitle => 'Cambiar nombre';

  @override
  String sharedCalendarsRemoveTitle(String name) {
    return '¿Quitar $name?';
  }

  @override
  String get sharedCalendarsRemoveBody =>
      'Sus eventos desaparecen de todos los calendarios del hogar. Tu calendario no cambia.';

  @override
  String get sharedCalendarsUpcomingTitle => 'Próximos eventos';

  @override
  String get sharedCalendarsUpcomingIntro =>
      'Lo que ve tu hogar de tus próximas dos semanas. Toca un evento para ocultarlo o mostrar más o menos. Un evento repetido cuenta como uno.';

  @override
  String get sharedCalendarsUpcomingFailed =>
      'No se pudieron cargar los próximos eventos.';

  @override
  String get sharedCalendarsUpcomingEmpty =>
      'No hay próximos eventos en tus calendarios compartidos.';

  @override
  String sharedCalendarsSeesDetails(String households) {
    return '$households: título y hora';
  }

  @override
  String sharedCalendarsSeesBusy(String households) {
    return '$households: solo ocupado';
  }

  @override
  String get sharedCalendarsSeesNothing => 'Tu hogar no ve esto';

  @override
  String get sharedCalendarsOverrideCalendar => 'Ajuste del calendario';

  @override
  String get sharedCalendarsOverrideHidden => 'Oculto';

  @override
  String get sharedCalendarsOverrideBusy => 'Ocupado';

  @override
  String get sharedCalendarsOverrideDetails => 'Con título';

  @override
  String get sharedCalendarsOverrideCalendarDesc =>
      'Se muestra según cómo compartas este calendario con cada hogar.';

  @override
  String get sharedCalendarsOverrideHiddenDesc => 'Ningún hogar lo ve.';

  @override
  String get sharedCalendarsOverrideBusyDesc =>
      'Los hogares que ven este calendario ven un bloque ocupado, sin título.';

  @override
  String get sharedCalendarsOverrideDetailsDesc =>
      'Los hogares que ven este calendario ven el título, aunque sea privado en tu calendario.';

  @override
  String get sharedCalendarsEventNoTitle => '(Sin título)';

  @override
  String sharedCalendarsEventChoice(String choice) {
    return 'Ajuste: $choice';
  }

  @override
  String get calendarConnectionErrorFetchFailed =>
      'No se pudo cargar este calendario en el último intento. Seguiremos intentándolo.';

  @override
  String get calendarConnectionErrorNotCalendar =>
      'Este enlace ya no devuelve un calendario. Quítalo y añade el enlace actual.';

  @override
  String get calendarConnectionErrorTooLarge =>
      'Este calendario es demasiado grande para sincronizar. Prueba con uno más pequeño.';

  @override
  String get calendarConnectionErrorUnauthorized =>
      'Este enlace ya no funciona. Puede que se haya restablecido o eliminado; añade el nuevo enlace.';

  @override
  String get calendarConnectionErrorOther =>
      'Este calendario no se pudo sincronizar.';

  @override
  String get calendarLinkSheetTitle => 'Añadir enlace de calendario';

  @override
  String get calendarLinkAddAction => 'Enlace de calendario';

  @override
  String get calendarLinkNameHint => 'Opcional, p. ej. Trabajo';

  @override
  String get calendarLinkUrlLabel => 'Enlace iCal privado';

  @override
  String get calendarLinkUrlHint => 'https:// o webcal://';

  @override
  String get calendarLinkPrivacyNote =>
      'Trata este enlace como una contraseña: quien lo tenga puede leer el calendario. mitlist lo guarda cifrado y no vuelve a mostrarlo.';

  @override
  String get calendarLinkErrorUrl =>
      'Introduce un enlace que empiece por https:// o webcal://.';

  @override
  String get calendarLinkErrorNotCalendar =>
      'Ese enlace no es un calendario. Copia la dirección iCal (.ics), no el enlace a la página web del calendario.';

  @override
  String get calendarLinkErrorFetch =>
      'No pudimos cargar ese calendario. Revisa el enlace y que el calendario siga compartido o publicado.';

  @override
  String get calendarLinkStepsTitle => 'Dónde encontrar el enlace';

  @override
  String get calendarLinkStepsGoogleTitle => 'Google Calendar';

  @override
  String get calendarLinkStepsGoogle =>
      'En un ordenador, abre Configuración, elige tu calendario en «Configuración de mis calendarios» y copia la «Dirección secreta en formato iCal» en Integrar el calendario.';

  @override
  String get calendarLinkStepsAppleTitle => 'Calendario de Apple iCloud';

  @override
  String get calendarLinkStepsApple =>
      'En la app Calendario, toca Calendarios y luego el botón de información junto al calendario. Activa Calendario público y copia el enlace. Cualquiera con el enlace puede verlo; en este teléfono, «Calendarios de este teléfono» es más privado.';

  @override
  String get calendarLinkStepsOutlookTitle => 'Outlook';

  @override
  String get calendarLinkStepsOutlook =>
      'En Outlook en la web, abre Configuración > Calendario > Calendarios compartidos, publica el calendario («Puede ver todos los detalles» o «Puede ver cuándo estoy ocupado») y copia el enlace ICS.';

  @override
  String get sharedCalendarsLimitReached =>
      'Has conectado 10 calendarios, el máximo. Quita uno para añadir otro.';

  @override
  String get calendarWhosAroundFreeAllDay => 'Libre todo el día';

  @override
  String calendarWhosAroundFreeFrom(String time) {
    return 'Libre desde las $time';
  }

  @override
  String calendarWhosAroundBusyUntil(String time) {
    return 'Ocupado hasta las $time';
  }

  @override
  String calendarWhosAroundBusyFrom(String time) {
    return 'Ocupado desde las $time';
  }

  @override
  String get calendarWhosAroundNotSharing => 'No comparte ningún calendario';

  @override
  String get calendarWhosAroundEveningAll => 'Todos están libres toda la noche';

  @override
  String get calendarWhosAroundSharersEveningAll =>
      'Todos los que comparten están libres toda la noche';

  @override
  String calendarWhosAroundEveningFrom(String time) {
    return 'Todos están libres desde las $time';
  }

  @override
  String calendarWhosAroundSharersEveningFrom(String time) {
    return 'Todos los que comparten están libres desde las $time';
  }

  @override
  String calendarWhosAroundEveningBetween(String start, String end) {
    return 'Todos están libres de $start a $end';
  }

  @override
  String calendarWhosAroundSharersEveningBetween(String start, String end) {
    return 'Todos los que comparten están libres de $start a $end';
  }

  @override
  String get calendarWhosAroundEveningNone =>
      'Por la noche no están todos libres';

  @override
  String get calendarWhosAroundSharersEveningNone =>
      'Por la noche no están libres todos los que comparten';

  @override
  String get calendarWhosAroundTapHint => 'Toca un día para consultarlo.';

  @override
  String get calendarTourHome =>
      'Novedad: mira cuándo está todo el mundo. Abre el calendario.';

  @override
  String get calendarTourShare =>
      'Comparte aquí tu calendario para que tu hogar sepa cuándo estás ocupado.';

  @override
  String get calendarTourAdd =>
      'Añade los calendarios de tu teléfono o un enlace. No se comparte nada hasta que lo elijas.';

  @override
  String get calendarTourChoices =>
      'Elige qué ve cada hogar: solo ocupado o con títulos.';

  @override
  String get calendarTourUpcoming => 'Oculta lo privado, evento por evento.';

  @override
  String get coachMarkNext => 'Siguiente';

  @override
  String get coachMarkSkip => 'Saltar';

  @override
  String get coachMarkDone => 'Entendido';

  @override
  String get sharedCalendarsShowMeHow => 'Enséñame cómo';

  @override
  String get sharedCalendarsIosPrivateNote =>
      'El iPhone no distingue los eventos privados, así que pueden verse con título. Oculta cualquier evento abajo.';

  @override
  String get sharedCalendarsHideEvent => 'Ocultar a tu hogar';

  @override
  String get sharedCalendarsShowAgain => 'Mostrar de nuevo';

  @override
  String get sharedCalendarsEventPrivateNote => 'Privado en tu calendario';

  @override
  String get sharedCalendarsEventFreeNote =>
      'Marcado como libre en tu calendario';

  @override
  String get sharedCalendarsNotSharedAnywhere =>
      'Ningún hogar ve este calendario.';

  @override
  String get sharedCalendarsSyncedJustNow => 'Sincronizado ahora mismo';

  @override
  String get sharedCalendarsSyncedYesterday => 'Sincronizado ayer';

  @override
  String coachMarkStepLabel(int step, int total) {
    return 'Consejo $step de $total';
  }

  @override
  String sharedCalendarsSyncedMinutes(int minutes) {
    return 'Sincronizado hace $minutes min';
  }

  @override
  String sharedCalendarsSyncedHours(int hours) {
    return 'Sincronizado hace $hours h';
  }

  @override
  String sharedCalendarsExplainDetailsNoPrivate(String household) {
    return '$household ve los títulos y horas de tus eventos.';
  }

  @override
  String get calendarWhosAroundExpand => 'Ver los horarios de todos';

  @override
  String get calendarWhosAroundCollapse => 'Ver menos';

  @override
  String sharedCalendarsSummaryBusy(String household) {
    return '$household: solo ocupado';
  }

  @override
  String sharedCalendarsSummaryDetails(String household) {
    return '$household: con títulos';
  }

  @override
  String sharedCalendarsSummaryNone(String household) {
    return '$household: no compartido';
  }

  @override
  String get sharedCalendarsSummaryNotShared => 'No compartido';

  @override
  String get sharedCalendarsShowChoices => 'Mostrar opciones de compartir';

  @override
  String get sharedCalendarsHideChoices => 'Ocultar opciones de compartir';

  @override
  String get pinwallPhotoUploading => 'Subiendo foto…';

  @override
  String get pinwallPhotoUploadFailed =>
      'La foto no se subió. Toca para reintentar.';

  @override
  String get expenseReceiptUploading => 'Subiendo tique…';

  @override
  String get expenseReceiptUploadFailed => 'El tique no se subió';

  @override
  String needsYouPaidYou(String name, String amount) {
    return '$name te pagó $amount';
  }

  @override
  String get needsYouPaidYouDetail => 'Confírmalo cuando lo hayas recibido';

  @override
  String needsYouPaidYouConfirmed(String name, String amount) {
    return 'Confirmado: $name te pagó $amount';
  }

  @override
  String shoppingTripItemsDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Compra hecha, $count artículos',
      one: 'Compra hecha, $count artículo',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Añadir $count artículos',
      one: 'Añadir $count artículo',
    );
    return '$_temp0';
  }

  @override
  String scanReviewAddItemsToList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Añadir $count artículos a una lista',
      one: 'Añadir $count artículo a una lista',
    );
    return '$_temp0';
  }

  @override
  String get accountDeleteNeedsSync =>
      'Algunos cambios aún no se han sincronizado. Conéctate a internet, deja que se sincronicen y luego elimina tu cuenta.';

  @override
  String get accountLogoutNeedsSync =>
      'Algunos cambios aún no se han sincronizado. Conéctate a internet, deja que se sincronicen y luego cierra sesión.';

  @override
  String accountFailedChangesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'No se pudieron guardar $count cambios',
      one: 'No se pudo guardar 1 cambio',
    );
    return '$_temp0';
  }

  @override
  String get accountLogoutFailedChangesBody =>
      'Si cierras sesión ahora, perderás lo que no se pudo guardar. Revísalo para reintentarlo o descartarlo.';

  @override
  String get accountDeleteFailedChangesBody =>
      'Si eliminas tu cuenta ahora, perderás lo que no se pudo guardar. Revísalo para reintentarlo o descartarlo.';

  @override
  String get accountReviewFailedChanges => 'Revisar cambios';

  @override
  String get accountLogOutAnyway => 'Cerrar sesión igualmente';

  @override
  String get accountGuestLogoutTitle =>
      '¿Cerrar sesión en la cuenta de invitado?';

  @override
  String get accountGuestLogoutBody =>
      'No podrás volver a entrar en una cuenta de invitado. Crea una cuenta antes para conservar tus hogares y todo lo que hay en ellos.';

  @override
  String get accountDeleteAnyway => 'Eliminar igualmente';

  @override
  String get pinwallCouldNotMoveNote => 'No se pudo mover la nota.';

  @override
  String get pinwallDeleteNote => 'Eliminar nota';

  @override
  String pinwallPhotosAdded(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fotos añadidas',
      one: '$count foto añadida',
    );
    return '$_temp0';
  }

  @override
  String get relativeToday => 'hoy';

  @override
  String get relativeYesterday => 'ayer';

  @override
  String relativeDaysAgo(int count) {
    return 'hace $count días';
  }

  @override
  String get notifPrefSectionHow => 'Cómo avisarte';

  @override
  String get notifPrefSectionWhat => 'De qué avisarte';

  @override
  String get authLoginHeading => 'Hola de nuevo';

  @override
  String get authSignupHeading => 'Crea tu cuenta';

  @override
  String get mealPlanChangeRecipe => 'Cambiar receta';

  @override
  String scanReviewAddItemsTo(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Añadir $count artículos a $list',
      one: 'Añadir $count artículo a $list',
    );
    return '$_temp0';
  }

  @override
  String get expenseRowYouPaid => 'Pagaste tú';

  @override
  String expenseRowYouOwe(String amount) {
    return 'Debes $amount';
  }

  @override
  String expenseRowYouLent(String amount) {
    return 'Prestaste $amount';
  }

  @override
  String expenseSettlementPaidYou(String name) {
    return '$name te pagó';
  }

  @override
  String expenseSettlementYouPaid(String name) {
    return 'Le pagaste a $name';
  }

  @override
  String expenseSuggestYouPay(String name) {
    return 'Le pagas a $name';
  }

  @override
  String expenseSuggestPaysYou(String name) {
    return '$name te paga';
  }

  @override
  String expenseSuggestPays(String payer, String payee) {
    return '$payer le paga a $payee';
  }

  @override
  String recipeDetailIngredientCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ingredientes',
      one: '$count ingrediente',
    );
    return '$_temp0';
  }

  @override
  String get expenseRecordShort => 'Registrar';

  @override
  String get recurringPaused => 'En pausa';

  @override
  String get loadErrorExpenses => 'No se pudieron cargar los gastos';

  @override
  String get loadErrorRecurring =>
      'No se pudieron cargar los gastos recurrentes';

  @override
  String get loadErrorChores => 'No se pudieron cargar las tareas';

  @override
  String get loadErrorCalendar => 'No se pudo cargar el calendario';

  @override
  String get authLoginWrongCredentials => 'Correo o contraseña incorrectos.';

  @override
  String get authTooManyAttempts =>
      'Demasiados intentos. Espera unos minutos y vuelve a intentarlo.';

  @override
  String get oauthCancelled => 'Se canceló el inicio de sesión.';

  @override
  String oauthFailed(String provider) {
    return 'No se pudo iniciar sesión con $provider. Vuelve a intentarlo o inicia sesión de otra forma.';
  }

  @override
  String get oauthEmailUnconfirmed =>
      'Ya existe una cuenta con este correo, pero la dirección nunca se confirmó. Inicia sesión con su correo y contraseña.';

  @override
  String oauthAccountTaken(String provider) {
    return 'Esa cuenta de $provider ya pertenece a otra cuenta de mitlist. Prueba con otra cuenta de $provider.';
  }

  @override
  String get sharedCalendarsUnsupported =>
      'Este servidor aún no ofrece calendarios compartidos.';

  @override
  String listItemCheckedToast(String name) {
    return 'Marcado: $name';
  }

  @override
  String listItemRemovedToast(String name) {
    return 'Quitado: $name';
  }

  @override
  String runningLowCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cosas se están acabando',
      one: '$count cosa se está acabando',
    );
    return '$_temp0';
  }

  @override
  String listDetailProgressShort(int done, int total) {
    return '$done de $total';
  }

  @override
  String get pinwallLinkExpenses => 'Gastos';

  @override
  String get pinwallDeleteNoteBody => 'Nadie del hogar la verá más.';

  @override
  String get notificationsRemoved => 'Notificación eliminada';

  @override
  String get choreStarterOpen => 'Elegir entre tareas comunes';

  @override
  String get choreStarterTitle => 'Tareas de casa';

  @override
  String get choreStarterIntro =>
      'Marca lo que necesita tu casa. Os turnáis entre todos, repartido en la semana, y puedes cambiarlo todo después.';

  @override
  String choreStarterAdd(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Añadir $countString tareas',
      one: 'Añadir 1 tarea',
    );
    return '$_temp0';
  }

  @override
  String choreStarterAdded(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString tareas añadidas',
      one: '1 tarea añadida',
    );
    return '$_temp0';
  }

  @override
  String get choreAnyoneTitle => 'Para quien pueda';

  @override
  String get choreDoneLatelyTitle => 'Hecho hace poco';

  @override
  String get choreComingTitle => 'Próximamente';

  @override
  String get choreWhenNeeded => 'Cuando haga falta';

  @override
  String get chorePutAwayTitle => 'Guardadas';

  @override
  String get choreNothingToday => 'Hoy no te toca nada';

  @override
  String choreNothingTodayNext(String chore, String day) {
    return 'Lo próximo para ti: $chore, $day';
  }

  @override
  String choreLastDoneBy(String name, num days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$name lo hizo hace $daysString días',
      one: '$name lo hizo ayer',
      zero: '$name lo hizo hoy',
    );
    return '$_temp0';
  }

  @override
  String choreLastDoneByWeeks(String name, num weeks) {
    final intl.NumberFormat weeksNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String weeksString = weeksNumberFormat.format(weeks);

    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$name lo hizo hace $weeksString semanas',
      one: '$name lo hizo hace una semana',
    );
    return '$_temp0';
  }

  @override
  String choreLastDoneByLong(String name) {
    return '$name lo hizo hace tiempo';
  }

  @override
  String choreLastDoneYou(num days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Lo hiciste hace $daysString días',
      one: 'Lo hiciste ayer',
      zero: 'Lo hiciste hoy',
    );
    return '$_temp0';
  }

  @override
  String choreLastDoneYouWeeks(num weeks) {
    final intl.NumberFormat weeksNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String weeksString = weeksNumberFormat.format(weeks);

    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'Lo hiciste hace $weeksString semanas',
      one: 'Lo hiciste hace una semana',
    );
    return '$_temp0';
  }

  @override
  String get choreLastDoneYouLong => 'Lo hiciste hace tiempo';

  @override
  String get choreNotDoneYet => 'Sin hacer todavía';

  @override
  String get choreWhyAlwaysYou => 'Esta siempre es tuya.';

  @override
  String choreWhyAlways(String name) {
    return 'Esta siempre la hace $name.';
  }

  @override
  String choreWhyRound(String name) {
    return 'Va por turnos y ahora le toca a $name.';
  }

  @override
  String get choreWhyLeastYou =>
      'Le toca a quien ha tenido menos que hacer últimamente. Esta vez, a ti.';

  @override
  String choreWhyLeast(String name) {
    return 'Le toca a quien ha tenido menos que hacer últimamente. Esta vez, a $name.';
  }

  @override
  String get choreWhyLotYou => 'Se sortea, y te ha tocado a ti.';

  @override
  String choreWhyLot(String name) {
    return 'Se sortea, y le ha tocado a $name.';
  }

  @override
  String choreWhyGivenYou(String name) {
    return 'Le tocaba a $name y ha pasado a ti.';
  }

  @override
  String choreWhyGiven(String name, String from) {
    return 'Le tocaba a $from, ahora a $name.';
  }

  @override
  String choreWhyTakenYou(String name) {
    return 'Has cogido este turno de $name.';
  }

  @override
  String get choreWhyNobody => 'De nadie en particular. Quien tenga un rato.';

  @override
  String get choreWhyWaiting =>
      'Lleva un tiempo esperando: es para quien pueda.';

  @override
  String get choreTurnNotToday => '¿Hoy no?';

  @override
  String get choreTurnTomorrow => 'Mañana';

  @override
  String get choreTurnNextTime => 'Esta vez no';

  @override
  String choreTurnDidItBy(String name) {
    return '$name lo hizo';
  }

  @override
  String choreTurnTakesBy(String name) {
    return '$name lo hará';
  }

  @override
  String get choreTurnTake => 'Lo hago yo';

  @override
  String get choreTurnPlanLabel => 'Plan';

  @override
  String get chorePutAwayAction => 'Guardarla';

  @override
  String get choreTakeUpAction => 'Retomarla';

  @override
  String get chorePutAwayWhy =>
      'Guardada por ahora. No le toca a nadie hasta que la retoméis.';

  @override
  String choreToastGiven(String chore, String name) {
    return '$chore: lo hará $name';
  }

  @override
  String choreToastTaken(String chore) {
    return '$chore: lo haces tú';
  }

  @override
  String choreToastMoved(String chore, String day) {
    return '$chore: $day';
  }

  @override
  String choreToastPutAway(String chore) {
    return '$chore: guardada';
  }

  @override
  String choreToastTakenUp(String chore) {
    return '$chore: de vuelta en el plan';
  }

  @override
  String choreToastDoneBy(String chore, String name) {
    return '$chore: hecho por $name';
  }

  @override
  String get choreSuppliesRunOut =>
      '¿Se ha acabado algo? Tócalo y estará en la lista.';

  @override
  String choreSupplyAdded(String supply, String list) {
    return '$supply está en $list';
  }

  @override
  String chorePiledUp(num count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString tareas llevan un tiempo esperando.',
      one: '1 tarea lleva un tiempo esperando.',
    );
    return '$_temp0';
  }

  @override
  String get choreStartAgain => 'Empezar de nuevo hoy';

  @override
  String get choreStartedAgain => 'Repartidas en los próximos días';

  @override
  String choreOfferRhythm(String chore, num days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$chore: últimamente se hace más o menos cada $daysString días.',
      one: '$chore: últimamente se hace casi cada día.',
    );
    return '$_temp0';
  }

  @override
  String choreOfferWeekday(String chore, String day, num times) {
    final intl.NumberFormat timesNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String timesString = timesNumberFormat.format(times);

    String _temp0 = intl.Intl.pluralLogic(
      times,
      locale: localeName,
      other: '$chore: las últimas $timesString veces se hizo en $day.',
      one: '$chore: la última vez se hizo en $day.',
    );
    return '$_temp0';
  }

  @override
  String choreOfferWeekdayYes(String day) {
    return 'Pasarla al $day';
  }

  @override
  String choreOfferMine(String chore, num times) {
    final intl.NumberFormat timesNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String timesString = timesNumberFormat.format(times);

    String _temp0 = intl.Intl.pluralLogic(
      times,
      locale: localeName,
      other: '$chore: las últimas $timesString veces lo hiciste tú.',
      one: '$chore: la última vez lo hiciste tú.',
    );
    return '$_temp0';
  }

  @override
  String get choreOfferMineYes => 'Siempre yo';

  @override
  String choreOfferPutAway(String chore, num weeks) {
    final intl.NumberFormat weeksNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String weeksString = weeksNumberFormat.format(weeks);

    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: '$chore: nadie la ha necesitado en $weeksString semanas.',
      one: '$chore: nadie la ha necesitado en una semana.',
    );
    return '$_temp0';
  }

  @override
  String get choreOfferNo => 'Dejarla como está';

  @override
  String choreOfferTaken(String chore) {
    return '$chore: plan cambiado';
  }

  @override
  String get choreWeeksTitle => 'Las últimas cuatro semanas';

  @override
  String get choreWeeksThis => 'Esta semana';

  @override
  String get choreWeeksEmpty =>
      'Todavía nada. Lo que se haga aparecerá aquí, con quién lo hizo.';

  @override
  String get choreHowOften => 'Cada cuánto';

  @override
  String get choreOtherRhythm => 'Otro ritmo';

  @override
  String get choreWhichDay => 'Día';

  @override
  String get choreCollectionDay => 'Sacar el';

  @override
  String choreDidTimes(String chore, num times) {
    final intl.NumberFormat timesNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String timesString = timesNumberFormat.format(times);

    return '$chore ×$timesString';
  }

  @override
  String choreWhyGivenAway(String name) {
    return 'Te tocaba a ti, ahora le toca a $name.';
  }

  @override
  String choreAxisWeeks(int weeks) {
    String _temp0 = intl.Intl.pluralLogic(
      weeks,
      locale: localeName,
      other: 'hace $weeks sem.',
      one: 'hace 1 sem.',
    );
    return '$_temp0';
  }

  @override
  String get choreAxisToday => 'hoy';

  @override
  String choreShowAll(int count) {
    return 'Ver las $count';
  }

  @override
  String get choreTurnOtherDay => '¿Otro día?';

  @override
  String get choreAroundTitle => 'En casa';

  @override
  String get choreGiveTo => 'Pasárselo a';

  @override
  String get choreDoneByOther => 'Ya lo hizo';

  @override
  String get choreEveryHowMany => 'Cada cuántos';

  @override
  String get expenseEditTitle => 'Editar gasto';

  @override
  String get expenseEditAction => 'Editar';

  @override
  String get expenseEditSaved => 'Gasto actualizado';

  @override
  String get expenseEditSplitNeedsServerUpdate =>
      'El reparto se podrá cambiar cuando este servidor se actualice.';

  @override
  String get balanceExplainTitle => 'Cómo se forma tu saldo';

  @override
  String get balanceExplainLink => 'Ver el detalle';

  @override
  String get balanceExplainEarlier => 'Gastos y pagos anteriores';

  @override
  String get balanceExplainWaiting => 'Cuenta cuando se sincronice';

  @override
  String balanceExplainYouPaidOn(String date) {
    return 'Pagaste tú · $date';
  }

  @override
  String balanceExplainPaidOn(String name, String date) {
    return 'Pagó $name · $date';
  }

  @override
  String get balanceExplainEmpty => 'Todavía nada ha cambiado tu saldo.';

  @override
  String get balanceExplainPooled =>
      'Los saldos se suman en el hogar, así que los mínimos pagos pueden mandar tu dinero a alguien con quien nunca compartiste un gasto. Al final todos quedan en paz.';

  @override
  String get expenseCreationSplitLikeLastTime => 'Repartido como la última vez';

  @override
  String get splitByItemTitle => 'Repartir por artículo';

  @override
  String splitByItemLine(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artículos',
      one: '1 artículo',
    );
    return 'Repartir por artículo · $_temp0';
  }

  @override
  String splitByItemLineParts(String parts) {
    return 'Por artículo · $parts';
  }

  @override
  String get splitByItemHint =>
      'Toca los nombres para decir de quién es cada artículo. Un artículo es de todos hasta que lo cambies.';

  @override
  String get monthSpendingTitle => 'Gastos';

  @override
  String monthSpendingLink(String amount) {
    return 'Gastado este mes · $amount';
  }

  @override
  String get monthSpendingLinkPlain => 'Gastos de este mes';

  @override
  String monthSpendingLastMonth(String amount) {
    return '$amount el mes anterior';
  }

  @override
  String monthSpendingNothing(String month) {
    return 'Nada gastado en $month';
  }

  @override
  String get monthSpendingPrevious => 'Mes anterior';

  @override
  String get monthSpendingNext => 'Mes siguiente';

  @override
  String repeatingRow(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Recurrente · $count facturas',
      one: 'Recurrente · 1 factura',
    );
    return '$_temp0';
  }

  @override
  String get splitByItemEveryone => 'Todos';

  @override
  String splitByItemSomeMore(String names, int more) {
    return '$names +$more';
  }

  @override
  String get repeatOfferMonthly => 'Añadido cada mes últimamente';

  @override
  String get repeatOfferWeekly => 'Añadido cada semana últimamente';

  @override
  String get repeatOfferAction => 'Repetir';

  @override
  String get repeatOfferDismiss => 'No sugerir para esto';

  @override
  String repeatOfferDoneMonthly(String date) {
    return 'Se repite cada mes desde el $date';
  }

  @override
  String repeatOfferDoneWeekly(String date) {
    return 'Se repite cada semana desde el $date';
  }

  @override
  String get splitByItemHintMany =>
      'Toca un artículo para elegir de quién es. Un artículo es de todos hasta que lo cambies.';

  @override
  String get listDetailStartShopping => 'Ir a comprar';

  @override
  String listShoppingNow(String name) {
    return '$name está haciendo la compra';
  }

  @override
  String listShoppingNowMore(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personas más',
      one: '1 persona más',
    );
    return '$name y $_temp0 están haciendo la compra';
  }

  @override
  String get groceryCategoryPantry => 'Despensa';

  @override
  String get groceryCategoryMeat => 'Carne';

  @override
  String get groceryCategoryDairy => 'Lácteos';

  @override
  String get groceryCategoryBeverages => 'Bebidas';

  @override
  String get groceryCategoryInternational => 'Internacional';

  @override
  String get groceryCategoryBakery => 'Panadería';

  @override
  String get groceryCategoryProduce => 'Frutas y verduras';

  @override
  String get groceryCategorySpreads => 'Para untar';

  @override
  String get groceryCategoryHealth => 'Salud';

  @override
  String get groceryCategoryFlowers => 'Flores';

  @override
  String get groceryCategoryPersonalCare => 'Cuidado personal';

  @override
  String get groceryCategoryFrozen => 'Congelados';

  @override
  String get groceryCategoryBaby => 'Bebé';

  @override
  String get groceryCategoryHousehold => 'Hogar';

  @override
  String get groceryCategoryFish => 'Pescado';

  @override
  String get groceryCategorySnacks => 'Aperitivos';

  @override
  String get groceryCategoryPet => 'Mascotas';

  @override
  String get mealPlanShopForWeek => 'Comprar para esta semana';

  @override
  String get mealPlanNewListName => 'Compra';

  @override
  String listPlanItemsInto(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count artículos en $list',
      one: '1 artículo en $list',
    );
    return '$_temp0';
  }

  @override
  String listPlanAlreadyOn(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ya están',
      one: '1 ya está',
    );
    return '$_temp0';
  }

  @override
  String get listPlanProbablyHave => 'Probablemente en casa';

  @override
  String get listPlanBoughtToday => 'Comprado hoy';

  @override
  String get listPlanBoughtYesterday => 'Comprado ayer';

  @override
  String listPlanBoughtOn(String weekday) {
    return 'Comprado el $weekday';
  }

  @override
  String get listPlanStaple => 'Suele estar en la despensa';

  @override
  String listPlanSkipped(String recipes) {
    return 'No leídas en este dispositivo, se omiten: $recipes';
  }

  @override
  String listPlanAddButton(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Añadir $count artículos',
      one: 'Añadir 1 artículo',
      zero: 'Nada que añadir',
    );
    return '$_temp0';
  }

  @override
  String listPlanAdded(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count añadidos a $list',
      one: '1 añadido a $list',
    );
    return '$_temp0';
  }

  @override
  String listPlanAddedAlready(int count, String list, int already) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count añadidos a $list, $already ya estaban',
      one: '1 añadido a $list, $already ya estaban',
    );
    return '$_temp0';
  }

  @override
  String listPlanAllThere(String list) {
    return 'Todo ya está en $list';
  }

  @override
  String get commonOpen => 'Abrir';

  @override
  String get recipePlanForDinner => 'Planificar para la cena';

  @override
  String recipePlanOn(String day) {
    return 'Planificar para $day';
  }

  @override
  String get recipePlanDinnerPlanned => 'Cena planificada';

  @override
  String recipePlannedFor(String day) {
    return 'Planificado para $day';
  }

  @override
  String get cookModeTimerAlarmChannel => 'Temporizadores del modo cocina';

  @override
  String cookModeTimerDoneStep(int step, String time) {
    return 'Paso $step: temporizador de $time terminado';
  }

  @override
  String recipeSuggestedTagsFrom(String words) {
    return 'Sugeridas a partir de $words';
  }

  @override
  String recipeSuggestedTagSemantics(String tag, String words) {
    return 'Etiqueta sugerida $tag, a partir de $words';
  }

  @override
  String get recipeSuggestedTagRemove => 'Quitar';

  @override
  String recipeDuplicateFound(String title) {
    return '«$title» ya está en tus recetas.';
  }

  @override
  String get recipeDuplicateOpen => 'Abrirla';

  @override
  String get needsYouDueTomorrow => 'Para mañana';

  @override
  String get needsYouTomorrow => 'Mañana';

  @override
  String get needsYouKindBill => 'Factura';

  @override
  String needsYouBillDueToday(String amount) {
    return '$amount · vence hoy';
  }

  @override
  String needsYouBillDueTomorrow(String amount) {
    return '$amount · vence mañana';
  }

  @override
  String needsYouBillDueOn(String amount, String weekday) {
    return '$amount · vence el $weekday';
  }

  @override
  String get notificationChoresTodayTitle => 'Tus tareas de hoy';

  @override
  String notificationChoresTodayBody(String chores) {
    return '$chores';
  }

  @override
  String get aisleVegetables => 'Verduras';

  @override
  String get aisleFruit => 'Fruta';

  @override
  String get aisleHerbs => 'Hierbas aromáticas';

  @override
  String get aisleMeatAndFish => 'Carne y pescado';

  @override
  String get memberSearchHint => 'Buscar a alguien';

  @override
  String get memberSearchNoMatch => 'Nadie con ese nombre';

  @override
  String memberListShowAll(int count) {
    return 'Mostrar los $count';
  }

  @override
  String get memberListShowFewer => 'Mostrar menos';

  @override
  String sheetGroupSettingsFormerMembersCount(int count) {
    return 'Antiguos miembros ($count)';
  }

  @override
  String get expenseCreationSplitEveryone => 'Todos';

  @override
  String get expenseCreationSplitNoOne => 'Nadie';

  @override
  String calendarWhosAroundOthersNotSharing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count más no comparten calendario',
      one: '1 más no comparte calendario',
    );
    return '$_temp0';
  }

  @override
  String get weekStoryTitle => 'Tu semana en casa';

  @override
  String weekStoryLastWeek(String parts) {
    return 'La semana pasada: $parts.';
  }

  @override
  String weekStoryThisWeek(String parts) {
    return 'Esta semana: $parts.';
  }

  @override
  String weekStoryChoresDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tareas hechas',
      one: '1 tarea hecha',
    );
    return '$_temp0';
  }

  @override
  String weekStoryItemsBought(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cosas compradas',
      one: '1 cosa comprada',
    );
    return '$_temp0';
  }

  @override
  String weekStoryMealsHad(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count comidas en el plan',
      one: '1 comida en el plan',
    );
    return '$_temp0';
  }

  @override
  String weekStoryBillToday(String name) {
    return '$name vence hoy';
  }

  @override
  String weekStoryBillTomorrow(String name) {
    return '$name vence mañana';
  }

  @override
  String weekStoryBillOn(String name, String day) {
    return '$name vence el $day';
  }

  @override
  String weekStoryChoresAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tareas pendientes',
      one: '1 tarea pendiente',
    );
    return '$_temp0';
  }

  @override
  String weekStoryMealsAhead(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count comidas planificadas',
      one: '1 comida planificada',
    );
    return '$_temp0';
  }

  @override
  String get weekStoryLastWeekHeader => 'La semana pasada';

  @override
  String get weekStoryThisWeekHeader => 'Esta semana';

  @override
  String get weekStoryQuietWeek => 'Una semana tranquila.';

  @override
  String get weekStoryNothingAhead => 'Aún no hay nada planeado.';

  @override
  String get listNotifyMe => 'Avisarme';

  @override
  String listNotifyMeOn(String listName) {
    return 'Te avisaremos cuando alguien añada algo a $listName';
  }

  @override
  String listNotifyMeOff(String listName) {
    return 'Ya no recibirás avisos de $listName';
  }

  @override
  String get listNotifyMeFailed => 'No se pudo cambiar. Inténtalo de nuevo.';

  @override
  String notificationListUpdatedSeveralBody(String actorName, int others,
      int count, String listName, String groupName) {
    String _temp0 = intl.Intl.pluralLogic(
      others,
      locale: localeName,
      other: '$others personas más',
      one: 'otra persona',
    );
    return '$actorName y $_temp0 añadieron $count artículos a $listName en $groupName.';
  }

  @override
  String weekStoryGroupTitle(String groupName) {
    return 'Tu semana en $groupName';
  }

  @override
  String memberStayTooltip(String name) {
    return 'Cuándo se va $name';
  }

  @override
  String get memberStayTitle => 'Se queda hasta';

  @override
  String get memberStayExplain =>
      'Para un invitado o alguien que subalquila. Después de su último día deja el hogar como cualquiera que se va: lo que debe o le deben se mantiene y se puede saldar, y sus tareas pasan a los demás.';

  @override
  String get memberStayPick => 'Elegir un día';

  @override
  String get memberStayChange => 'Cambiar el día';

  @override
  String get memberStayKeep => 'Ya no se va';

  @override
  String memberLeavesOn(String date) {
    return 'Se va el $date';
  }

  @override
  String memberStaySet(String name, String date) {
    return '$name se va el $date';
  }

  @override
  String memberStaySetYou(String date) {
    return 'Te vas el $date';
  }

  @override
  String memberStayCleared(String name) {
    return '$name se queda';
  }

  @override
  String get memberStayClearedYou => 'Te quedas';

  @override
  String memberStayMany(String names) {
    return 'Se van pronto: $names';
  }

  @override
  String moneyStaySettleYou(String date) {
    return 'Te vas el $date. Salda lo pendiente antes de irte.';
  }

  @override
  String moneyStaySettleOne(String name, String date) {
    return '$name se va el $date. Saldad lo pendiente antes de que se vaya.';
  }

  @override
  String get notificationStayEndingYouTitle => 'Salda antes de irte';

  @override
  String notificationStayEndingYouBody(String groupName) {
    return 'Tu estancia en $groupName termina pronto. Revisa tu saldo y salda lo pendiente.';
  }

  @override
  String notificationStayEndingHousemateTitle(String actorName) {
    return 'Saldar con $actorName';
  }

  @override
  String notificationStayEndingHousemateBody(
      String actorName, String groupName) {
    return '$actorName deja $groupName pronto. Saldad lo pendiente antes de que se vaya.';
  }

  @override
  String notificationMovedOutTitle(String groupName) {
    return '¿Te mudaste de $groupName?';
  }

  @override
  String notificationMovedOutBody(
      String actorName, String groupName, String date) {
    return '$actorName dice que te mudaste de $groupName. Te vas el $date, salvo que sigas viviendo allí.';
  }

  @override
  String notificationMemberClaimTitle(String actorName) {
    return '¿$actorName está aquí dos veces?';
  }

  @override
  String notificationMemberClaimBody(
      String actorName, String guestName, String groupName) {
    return '$actorName dice que la cuenta de invitado $guestName en $groupName era suya, en otro teléfono. Di si es cierto en los ajustes del hogar.';
  }

  @override
  String get notificationMemberClaimYouTitle => '¿Sigues siendo tú?';

  @override
  String notificationMemberClaimYouBody(String actorName, String groupName) {
    return '$actorName dice que esta cuenta de invitado en $groupName era suya. Si es tuya, abre mitlist y seguirá siendo tuya.';
  }

  @override
  String get recurringSplitEveryone =>
      'Dividido entre todos los que viven aquí';

  @override
  String activityAddedManyToList(int count, String list, String when) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cosas añadidas',
      one: '1 cosa añadida',
    );
    return '$_temp0 a $list · $when';
  }

  @override
  String activityTickedOff(String name, String list, String when) {
    return 'Tachado en $list: $name · $when';
  }

  @override
  String activityTickedOffMany(int count, String list, String when) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cosas tachadas',
      one: '1 cosa tachada',
    );
    return '$_temp0 en $list · $when';
  }

  @override
  String activityDeletedExpense(String name, String amount, String when) {
    return 'Gasto eliminado: $name ($amount) · $when';
  }

  @override
  String activityDeletedExpenseGeneric(String when) {
    return 'Un gasto eliminado · $when';
  }

  @override
  String activityPaid(String name, String amount, String when) {
    return 'Pagado $amount a $name · $when';
  }

  @override
  String activityConfirmedPaymentFrom(String amount, String name, String when) {
    return 'Confirmado: $amount de $name · $when';
  }

  @override
  String activityConfirmedPaymentTo(String name, String amount, String when) {
    return 'Confirmado: $amount pagados a $name · $when';
  }

  @override
  String activityDeclinedPaymentFrom(String amount, String name, String when) {
    return 'Rechazado: $amount de $name · $when';
  }

  @override
  String activityDeclinedPaymentTo(String name, String amount, String when) {
    return 'Rechazado: $amount pagados a $name · $when';
  }

  @override
  String get activityYouObject => 'ti';

  @override
  String activitySkippedChore(String name, String when) {
    return 'Turno saltado: $name · $when';
  }

  @override
  String activityMovedChore(String name, String day, String when) {
    return 'Pasado al $day: $name · $when';
  }

  @override
  String activityHandedOnChore(String name, String person, String when) {
    return 'Pasado a $person: $name · $when';
  }

  @override
  String activityHandedOnChoreToYou(String name, String when) {
    return 'Te pasó $name · $when';
  }

  @override
  String activityPinnedNote(String text, String when) {
    return 'Nota fijada: $text · $when';
  }

  @override
  String activityPinnedNoteGeneric(String when) {
    return 'Una nota fijada · $when';
  }

  @override
  String get hubActivitySeeAll => 'Ver todo';

  @override
  String get activityFeedLoadMoreError => 'No se ha podido cargar más.';

  @override
  String get tabIntroChoresTurns =>
      'Las tareas van por turnos. ¿A quién le toca sacar la basura?';

  @override
  String get tabIntroChoresSolo =>
      'Las tareas vuelven solas. ¿Empiezas por la basura?';

  @override
  String get tabIntroChoresSoloAction => 'Basura cada semana';

  @override
  String tabIntroChoresAdded(String chore, String name) {
    return 'Tarea añadida: $chore. Empieza $name.';
  }

  @override
  String tabIntroChoresAddedYou(String chore) {
    return 'Tarea añadida: $chore. Empiezas tú.';
  }

  @override
  String get tabIntroMoney =>
      '¿Has pagado algo para la casa? Añádelo y se reparte solo.';

  @override
  String get tabIntroKitchen =>
      'Empieza por un plato que cocines a menudo: el menú de la semana y la lista de la compra salen de ahí.';

  @override
  String get tabIntroCalendar =>
      'Comparte tu calendario para ver cuándo está todo el mundo. Tú eliges qué ven los demás.';

  @override
  String get coldStartHouseholdName => 'Casa';

  @override
  String get coldStartListName => 'Compra';

  @override
  String get coldStartComposerHint => '¿Qué necesitas?';

  @override
  String get coldStartHaveInvite => 'Invitación';

  @override
  String get coldStartSignIn => 'Entrar';

  @override
  String get coldStartOffline =>
      'Guardado en este móvil. Llegará a tu hogar en cuanto tengas conexión.';

  @override
  String get coldStartRefused =>
      'Esta lista solo está en este móvil. Con una cuenta la conservas y puedes compartirla.';

  @override
  String get stapleMilk => 'Leche';

  @override
  String get stapleBread => 'Pan';

  @override
  String get stapleEggs => 'Huevos';

  @override
  String get stapleButter => 'Mantequilla';

  @override
  String get stapleBananas => 'Plátanos';

  @override
  String get stapleCoffee => 'Café';

  @override
  String listStapleAdd(String item) {
    return 'Añadir $item';
  }

  @override
  String get haveInviteTitle => 'Tengo una invitación';

  @override
  String get haveInviteContinue => 'Continuar';

  @override
  String joinPreviewHousehold(String household, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personas',
      one: '1 persona',
    );
    return 'Vas a unirte a $household · $_temp0';
  }

  @override
  String joinPreviewInviter(String inviter, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personas',
      one: '1 persona',
    );
    return 'Vas a unirte al hogar de $inviter · $_temp0';
  }

  @override
  String get shareCopied => 'Copiado. Pégalo en un mensaje.';

  @override
  String get shareCopyByHand => 'Copia esto y envíalo';

  @override
  String listShareHeader(String list) {
    return 'En nuestra lista «$list»:';
  }

  @override
  String listShareMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '…y $count más',
      one: '…y 1 más',
    );
    return '$_temp0';
  }

  @override
  String listShareJoin(String link) {
    return 'Añade cosas conmigo en mitlist: $link';
  }

  @override
  String listShareSpokenCode(String code) {
    return 'O abre mitlist y escribe el código $code.';
  }

  @override
  String get yourNameTitle => '¿Cómo quieres que te llamen?';

  @override
  String get yourNameBody =>
      'Tus compañeros de casa ven este nombre junto a lo que añades.';

  @override
  String get yourNameSave => 'Continuar';

  @override
  String inviteCodeScreenTitle(String household) {
    return 'Unirse a $household';
  }

  @override
  String get inviteCodeScreenSay =>
      'Escanea esto o escribe estas letras en mitlist:';

  @override
  String get inviteCodeScreenType =>
      'Escanea esto o escribe este código en mitlist:';

  @override
  String get inviteCodeScreenValid => 'Válido durante 48 horas.';

  @override
  String saveAccountTitle(String household) {
    return 'Mantén $household a salvo';
  }

  @override
  String get saveAccountBody =>
      'Guarda tu cuenta para poder volver a entrar desde un móvil nuevo. Tus listas se quedan como están.';

  @override
  String get handoverTitle => 'mitlist en otro dispositivo';

  @override
  String get handoverPageTitle => 'Otro dispositivo';

  @override
  String handoverRowValue(String name) {
    return 'Tu móvil u ordenador, y sigues siendo $name';
  }

  @override
  String handoverIntroPhoneBrowser(String name) {
    return 'Instala la app, vuelve aquí y ábrela. Sigues como $name, con todo lo que tienes aquí.';
  }

  @override
  String handoverIntroScan(String name) {
    return 'Escanea esto con la cámara de tu móvil. Allí sigues como $name, con todo lo que tienes aquí.';
  }

  @override
  String handoverIntroApp(String address, String signIn, String device) {
    return 'En un ordenador, abre $address, elige «$signIn» y luego «$device», y escribe este código.';
  }

  @override
  String get handoverOtherPhone => 'Con otro móvil, escanéalo con la cámara.';

  @override
  String get handoverGetApp => 'Instalar la app';

  @override
  String handoverOpenApp(String name) {
    return 'Abrir la app como $name';
  }

  @override
  String handoverTypeCode(String signIn, String device) {
    return 'O abre la app, elige «$signIn» y luego «$device», y escribe este código:';
  }

  @override
  String handoverOnce(String time) {
    return 'Vale una vez, hasta las $time. No se lo enseñes a nadie: quien lo use eres tú.';
  }

  @override
  String get handoverRanOut => 'Este código ha caducado.';

  @override
  String get handoverNewCode => 'Código nuevo';

  @override
  String handoverTaken(String name) {
    return 'Ya eres $name también en tu otro dispositivo.';
  }

  @override
  String handoverNotYou(String button) {
    return '¿No has sido tú? Elige «$button».';
  }

  @override
  String get signOutOthers => 'Cerrar sesión en los demás';

  @override
  String get signOutOthersBody =>
      'Se cierra la sesión al momento en los demás móviles y navegadores donde usas mitlist. Aquí sigue abierta.';

  @override
  String get signOutOthersGuest =>
      'Para volver allí necesitas un código nuevo de aquí.';

  @override
  String get signOutOthersDone => 'Sesión cerrada en los demás';

  @override
  String handoverAskTitle(String name) {
    return '¿Seguir como $name?';
  }

  @override
  String get handoverAskTitlePlain => '¿Seguir aquí?';

  @override
  String handoverAskWith(String households) {
    return 'Con $households, igual que en tu otro dispositivo.';
  }

  @override
  String handoverAskButton(String name) {
    return 'Seguir como $name';
  }

  @override
  String get handoverAskButtonPlain => 'Seguir aquí';

  @override
  String handoverNotYours(String name) {
    return '¿No eres $name? Entonces no sigas: pídele a $name una invitación.';
  }

  @override
  String get handoverLeavesList =>
      'La lista que empezaste en este dispositivo se pierde: nunca se guardó en una cuenta.';

  @override
  String handoverLeavesAccount(String other) {
    return 'Ahora está abierta la sesión de $other y se cerrará.';
  }

  @override
  String handoverAlready(String name) {
    return 'Aquí ya eres $name.';
  }

  @override
  String get handoverOpen => 'Abrir mitlist';

  @override
  String get handoverGoneTitle => 'Este código ya no sirve';

  @override
  String handoverGoneBody(String page) {
    return 'Un código vale una vez y diez minutos. Saca otro en el otro dispositivo: abre tu perfil y luego «$page».';
  }

  @override
  String get handoverUseCode => 'Código de tu otro dispositivo';

  @override
  String handoverUseCodeHint(String page) {
    return 'En el dispositivo donde usas mitlist, abre tu perfil y luego «$page».';
  }

  @override
  String get saveAccountInApp => 'Seguir en la app';

  @override
  String saveAccountLine(String household) {
    return 'Mantén $household a salvo: guarda tu cuenta';
  }

  @override
  String get saveAccountAction => 'Guardar cuenta';

  @override
  String get inviteExpiredNewCode => 'Tengo un código más nuevo';

  @override
  String get inviteExpiredOwnList => 'Empezar mi propia lista';

  @override
  String guestBackTitle(String name) {
    return 'Hola de nuevo, $name';
  }

  @override
  String get guestBackBody =>
      'Estabas aquí sin cuenta, así que este dispositivo no puede volver a iniciar tu sesión. Abre una invitación de tu hogar o escribe un código de otro dispositivo donde uses mitlist.';

  @override
  String get guestBackEnterCode => 'Escribir un código';

  @override
  String sameNameAsk(String name) {
    return 'Ya hay alguien llamado $name aquí. ¿Eras tú, en otro dispositivo?';
  }

  @override
  String get sameNameNo => 'No, es otra persona';

  @override
  String saveAccountLineBrowser(String name) {
    return 'Solo este navegador sabe que eres $name. Guarda tu cuenta para poder volver siempre.';
  }

  @override
  String get saveAccountBodyBrowser =>
      'Un navegador puede olvidarte, por ejemplo cuando se borran sus datos. Con una cuenta guardada siempre puedes volver. Tus listas se quedan como están.';

  @override
  String listShareWaiting(String day) {
    return 'Aún no se ha unido nadie. El enlace que enviaste vale hasta el $day.';
  }

  @override
  String get listShareRanOut =>
      'No se unió nadie y el enlace que enviaste ha caducado. ¿Enviar uno nuevo?';

  @override
  String get listShareAgain => 'Compartir otra vez';

  @override
  String listPeopleCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count personas comparten esta lista',
      one: 'Solo estás tú',
    );
    return '$_temp0';
  }

  @override
  String get listStartedJustNow => 'justo ahora';

  @override
  String listStartedMinutesAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'hace $count min',
      one: 'hace 1 min',
    );
    return '$_temp0';
  }

  @override
  String listStartedHoursAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count horas',
      one: '1 hora',
    );
    return 'hace $_temp0';
  }

  @override
  String listStartedDaysAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'hace $count días',
      one: 'ayer',
    );
    return '$_temp0';
  }

  @override
  String listStartedWhen(String when) {
    return 'Creada $when';
  }

  @override
  String listStartedBy(String name, String when) {
    return '$name creó la lista · $when';
  }

  @override
  String listStartedByYou(String when) {
    return 'Creaste la lista · $when';
  }

  @override
  String get listSomeone => 'Alguien';

  @override
  String listMemberJoined(String name) {
    return '$name se ha unido';
  }

  @override
  String listMemberJoinedAdded(String name, String item) {
    return '$name se ha unido · ha añadido $item';
  }

  @override
  String listNotifyAsk(String name, String item) {
    return '$name ha añadido $item. ¿Quieres enterarte de cambios así?';
  }

  @override
  String listNotifyAskSomeone(String item) {
    return 'Alguien ha añadido $item. ¿Quieres enterarte de cambios así?';
  }

  @override
  String get listNotifyAskYes => 'Activar notificaciones';

  @override
  String get listShareLine => '¿Con quién vives? Compárteles esta lista.';

  @override
  String get listShareAction => 'Compartir la lista';

  @override
  String get listShowCodeAction => 'Mostrar un código';

  @override
  String get listShareJustMe => 'Solo yo';

  @override
  String get listShareJustMeDone =>
      'Entendido. Para compartirla más tarde, abre el menú de la lista.';

  @override
  String get listSignInInsteadTitle => '¿Iniciar sesión con otra cuenta?';

  @override
  String get listSignInInsteadBody =>
      'Esta lista pertenece a la cuenta de invitado que usas ahora. Si inicias sesión, se queda atrás.';

  @override
  String get listSplitShopLine => '¿Repartir esta compra con el hogar?';

  @override
  String get listSplitShopAction => 'Repartir';

  @override
  String listNameAsk(String name) {
    return 'Tus compañeros de casa te ven como $name.';
  }

  @override
  String get listNameAskAction => 'Añadir tu nombre';

  @override
  String movedOutAskLine(String name, String date) {
    return '$name dice que te has mudado. Te vas el $date';
  }

  @override
  String get movedOutAskStillHere => 'Sigo viviendo aquí';

  @override
  String get movedOutAskConfirm => 'Es cierto';

  @override
  String get movedOutStillHereDone => 'Entendido: sigues viviendo aquí';

  @override
  String movedOutSheetTitle(String name) {
    return '¿$name se ha mudado?';
  }

  @override
  String movedOutSheetBody(String name, String date) {
    return 'Avisamos a $name, que tiene 7 días para responder «Sigo viviendo aquí». Sin respuesta, su último día será el $date.';
  }

  @override
  String get movedOutSheetMoney =>
      'Sus cuentas siguen visibles y se pueden saldar.';

  @override
  String get movedOutSheetConfirm => 'Sí, se ha mudado';

  @override
  String movedOutAskedToast(String name, String date) {
    return '$name tiene hasta el $date para responder';
  }

  @override
  String get movedOutWithdraw => 'Retirar';

  @override
  String movedOutWithdrawnToast(String name) {
    return '$name se queda';
  }

  @override
  String get memberRestoreAction => 'Volver a añadir';

  @override
  String memberRestoredToast(String name) {
    return '$name ha vuelto';
  }

  @override
  String memberLastHere(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Última visita hace $count días',
      one: 'Última visita ayer',
    );
    return '$_temp0';
  }

  @override
  String memberMovedIn(String month) {
    return 'Aquí desde $month';
  }

  @override
  String memberAskedMovedOut(String date) {
    return '¿Se ha mudado? Se va el $date';
  }

  @override
  String get memberMovedOutAction => 'Se ha mudado';

  @override
  String formerMoneyTitle(String name) {
    return 'Tus cuentas con $name';
  }

  @override
  String get formerMoneyIntro =>
      'Ya no vives aquí. Sigues viendo lo que debes y lo que te deben, y puedes saldarlo.';

  @override
  String get formerMoneyPayments => 'Pagos';

  @override
  String get formerMoneyExpenses => 'Gastos en los que estás';

  @override
  String get formerHouseholdsSection => 'Hogares que has dejado';

  @override
  String activityRemovedMember(String person, String when) {
    return '$person ya no está en el hogar · $when';
  }

  @override
  String activityRestoredMember(String person, String when) {
    return '$person vuelve a estar en el hogar · $when';
  }

  @override
  String activityAskedMovedOut(String person, String when) {
    return 'Aviso: $person se ha mudado · $when';
  }

  @override
  String activityAskedMovedOutYou(String when) {
    return 'Dijo que te has mudado · $when';
  }

  @override
  String activityStillLivesHere(String when) {
    return 'Todavía aquí · $when';
  }

  @override
  String activityMovedOutWithdrawn(String person, String when) {
    return '$person se queda al final · $when';
  }

  @override
  String activityHouseholdRenamed(String name, String when) {
    return 'Nuevo nombre del hogar: $name · $when';
  }

  @override
  String activityHouseholdEdited(String when) {
    return 'Ajustes del hogar cambiados · $when';
  }

  @override
  String activitySectionEdited(String name, String when) {
    return 'Sección cambiada: $name · $when';
  }

  @override
  String get memberClaimAction => 'Era yo';

  @override
  String get memberClaimTakeBack => 'Retirar';

  @override
  String get memberClaimReview => 'Revisar';

  @override
  String get memberClaimMineWaiting =>
      'Dijiste que eras tú; alguien del hogar lo confirma';

  @override
  String memberClaimMineOn(String date) {
    return 'Dijiste que eras tú; tuyo el $date';
  }

  @override
  String memberClaimTheirs(String person) {
    return '$person dice que era su cuenta';
  }

  @override
  String memberClaimLine(String person, String guest) {
    return '$person dice que la cuenta de invitado $guest era suya, en otro teléfono.';
  }

  @override
  String thatWasMeTitle(String guest) {
    return '¿Eras tú $guest?';
  }

  @override
  String thatWasMeConfirmTitle(String person) {
    return '¿$person está aquí dos veces?';
  }

  @override
  String thatWasMeIntro(String guest) {
    return 'Si usaste mitlist como $guest en otro teléfono, todo lo que $guest hizo aquí pasa a ser tuyo.';
  }

  @override
  String thatWasMeConfirmIntro(String person, String guest) {
    return '$person dice que la cuenta de invitado $guest era suya, en otro teléfono. Si es cierto, todo lo hecho aquí con ella pasa a $person.';
  }

  @override
  String get thatWasMeMovesLabel => 'Lo que pasa';

  @override
  String thatWasMeItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cosas en listas',
      one: '1 cosa en una lista',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeExpenses(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count gastos',
      one: '1 gasto',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeChores(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tareas pendientes',
      one: '1 tarea pendiente',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeRecipes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recetas',
      one: '1 receta',
    );
    return '$_temp0';
  }

  @override
  String thatWasMeNotes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notas',
      one: '1 nota',
    );
    return '$_temp0';
  }

  @override
  String get thatWasMeNothing => 'Nada más que su lugar aquí';

  @override
  String thatWasMeBalanceOwed(String guest, String amount) {
    return 'A $guest le deben $amount';
  }

  @override
  String thatWasMeBalanceOwes(String guest, String amount) {
    return '$guest debe $amount';
  }

  @override
  String thatWasMeBalanceEven(String guest) {
    return '$guest está al día';
  }

  @override
  String get thatWasMeBalanceNoteYou =>
      'Se suma a tu saldo. Los pagos entre vosotros dos se eliminan.';

  @override
  String thatWasMeBalanceNoteThem(String person) {
    return 'Se suma al saldo de $person. Los pagos entre los dos se eliminan.';
  }

  @override
  String thatWasMeMovedInYou(String date) {
    return 'Tu llegada cuenta desde $date.';
  }

  @override
  String thatWasMeMovedInThem(String person, String date) {
    return 'La llegada de $person cuenta desde $date.';
  }

  @override
  String thatWasMeWaits(String guest) {
    return 'Alguien del hogar lo confirma. Si $guest vuelve a usar mitlist, se cancela.';
  }

  @override
  String thatWasMeCompletesOn(String date, String guest) {
    return 'Ocurre el $date, salvo que $guest vuelva a usar mitlist.';
  }

  @override
  String thatWasMeEarlier(String name) {
    return '$name (antes)';
  }

  @override
  String get thatWasMeNoUndo => 'No se puede deshacer.';

  @override
  String get thatWasMeYes => 'Sí, era yo';

  @override
  String thatWasMeConfirmYes(String person) {
    return 'Sí, era $person';
  }

  @override
  String get thatWasMeConfirmNo => 'No';

  @override
  String get thatWasMeAskedToast => 'Se pregunta a tu hogar';

  @override
  String thatWasMePairToast(String date) {
    return 'Ocurre el $date';
  }

  @override
  String thatWasMeMergedToast(String person) {
    return 'Ahora una sola cuenta: $person';
  }

  @override
  String get thatWasMeRefusedToast => 'No cambia nada';

  @override
  String get thatWasMeTakenBackToast => 'Retirado';

  @override
  String thatWasMeSeenRecently(String guest) {
    return '$guest usó mitlist en la última hora: esa cuenta sigue en uso.';
  }

  @override
  String thatWasMeReturned(String guest) {
    return '$guest ha usado mitlist desde entonces: es otra persona.';
  }

  @override
  String thatWasMeRefusedRecently(String guest) {
    return 'Alguien del hogar dijo que no sobre $guest hace poco. Puedes volver a preguntar en un mes.';
  }

  @override
  String activityClaimedMember(String person, String when) {
    return '«Era yo»: $person · $when';
  }

  @override
  String activityMergedMember(String person, String when) {
    return 'La misma persona que $person · $when';
  }

  @override
  String get accountGuestSaveRow => 'Guardar tu cuenta';

  @override
  String get accountSwitchHousehold => 'Cambiar de hogar';

  @override
  String get accountNotificationsRow => 'Notificaciones';

  @override
  String get accountConnectionsRow => 'Conexiones';

  @override
  String get accountAccountSection => 'Cuenta';

  @override
  String get accountYourDataRow => 'Tus datos';

  @override
  String get accountYourDataRowValue =>
      'Exportar, privacidad, eliminar la cuenta';

  @override
  String get accountYourDataTitle => 'Tus datos';

  @override
  String get accountAboutSupportRow => 'Información y ayuda';

  @override
  String householdChoreZonesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count zonas',
      one: '1 zona',
      zero: 'Ninguna todavía',
    );
    return '$_temp0';
  }

  @override
  String householdSectionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count secciones',
      one: '1 sección',
      zero: 'Ninguna todavía',
    );
    return '$_temp0';
  }

  @override
  String momentListFinished(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ya está todo: $count cosas.',
      one: 'Ya está todo.',
    );
    return '$_temp0';
  }

  @override
  String momentListFinishedWith(num count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ya está todo: $count cosas, entre tú y $name.',
      one: 'Ya está todo, entre tú y $name.',
    );
    return '$_temp0';
  }

  @override
  String momentListFinishedTogether(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ya está todo: $count cosas, entre todos.',
      one: 'Ya está todo, entre todos.',
    );
    return '$_temp0';
  }

  @override
  String momentTripFinished(num count, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cosas',
      one: 'Una cosa',
    );
    return 'Listo, la compra. $_temp0, $total.';
  }

  @override
  String momentTripFinishedNoTotal(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cosas.',
      one: 'Una cosa.',
    );
    return 'Listo, la compra. $_temp0';
  }

  @override
  String momentScanAdded(num count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cosas más en $list.',
      one: 'Una cosa más en $list.',
    );
    return '$_temp0';
  }

  @override
  String momentTickedBy(String item, String name) {
    return '$item, marcado por $name';
  }

  @override
  String get momentDayToday => 'hoy';

  @override
  String get momentDayTomorrow => 'mañana';

  @override
  String get momentChoresWeekDone => 'Esta semana está todo hecho.';

  @override
  String momentChoreDoneBy(String chore, String name) {
    return '$chore, hecho por $name';
  }

  @override
  String momentBalanceEven(String name) {
    return '$name y tú estáis en paz.';
  }

  @override
  String get momentBalanceEvenAll => 'Estás en paz con todos.';

  @override
  String momentPaidYou(String name, String amount) {
    return '$name te ha pagado $amount';
  }

  @override
  String get momentCookFirst => 'Cocinado aquí por primera vez.';

  @override
  String momentCookTimes(String nth) {
    return 'Cocinado aquí por $nth vez.';
  }

  @override
  String momentCookedOn(String date) {
    return 'Cocinado el $date';
  }

  @override
  String momentDinnersPlanned(String day) {
    return 'Cenas planeadas hasta el $day.';
  }

  @override
  String get momentKeepsakeMonth => 'Un mes aquí.';

  @override
  String momentKeepsakeYears(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count años aquí.',
      one: 'Un año aquí.',
    );
    return '$_temp0';
  }

  @override
  String momentKeepsakeCooks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cocinado aquí $count veces.',
      one: 'Cocinado aquí una vez.',
    );
    return '$_temp0';
  }

  @override
  String get momentKeepsakeTakeDown => 'Quitar';

  @override
  String get momentPinned => 'Fijada.';

  @override
  String momentPinnedBy(String name) {
    return '$name la ha fijado.';
  }

  @override
  String momentMovedBy(String name) {
    return '$name la ha movido.';
  }

  @override
  String momentLineForMeal(String day, String recipe) {
    return 'para el $day: $recipe';
  }

  @override
  String momentLineForMealToday(String recipe) {
    return 'para hoy: $recipe';
  }

  @override
  String momentMealAllIn(String day, String recipe) {
    return 'Ya está todo para el $day: $recipe.';
  }

  @override
  String momentMealAllInToday(String recipe) {
    return 'Ya está todo para hoy: $recipe.';
  }

  @override
  String get momentMealAllInLabel => 'Ya está todo';

  @override
  String momentLeftoversOffer(String recipe) {
    return '¿Las sobras de $recipe para comer?';
  }

  @override
  String get momentLeftoversPlan => 'Planear para comer';

  @override
  String momentShopInBalance(String list, String day) {
    return '+ $list, $day';
  }

  @override
  String momentReceiptTicked(num count, String list, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'El tique ha marcado $count cosas en $list y ha repartido $amount.',
      one: 'El tique ha marcado una cosa en $list y ha repartido $amount.',
    );
    return '$_temp0';
  }

  @override
  String momentReceiptTickedLists(num count, String amount) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'El tique ha marcado $count cosas en las listas y ha repartido $amount.',
      one: 'El tique ha marcado una cosa en las listas y ha repartido $amount.',
    );
    return '$_temp0';
  }

  @override
  String get momentSuppliesIn => 'Productos comprados';

  @override
  String momentRippleRotaFrom(String name, String day) {
    return '$name entra en los turnos a partir del $day.';
  }

  @override
  String momentRippleRotaNow(String name) {
    return '$name ya entra en los turnos.';
  }

  @override
  String momentRippleTurnsPassed(String name) {
    return 'Los turnos de $name pasan ahora al resto.';
  }

  @override
  String momentRippleAwayLater(String name, String start, String end) {
    return '$name está fuera del $start al $end; sus turnos pasan al resto.';
  }

  @override
  String momentRippleAway(String name, String date) {
    return '$name está fuera hasta el $date; sus turnos pasan al resto.';
  }

  @override
  String momentRippleBillsJoin(String name) {
    return 'Las facturas recurrentes incluyen a $name desde la próxima.';
  }

  @override
  String momentRippleBillsLeave(String name) {
    return 'Las facturas recurrentes siguen sin $name desde la próxima.';
  }

  @override
  String get listItemTickedByReceipt => 'Marcado por el tique';

  @override
  String get listItemReceiptOpen => 'Abrir el gasto';

  @override
  String momentAwayHandedDay(String name, String day) {
    return '$name está fuera; este te toca hasta el $day.';
  }

  @override
  String momentAwayHandedDate(String name, String date) {
    return '$name está fuera; este te toca hasta el $date.';
  }

  @override
  String get momentAwayBack => 'Tus turnos vuelven a ser tuyos.';

  @override
  String get errorServerOlder =>
      'Este servidor usa una versión de mitlist más antigua que la app. Pide a quien lo gestiona que lo actualice.';

  @override
  String get errorAppOlder =>
      'Este servidor usa una versión de mitlist más nueva que la app. Actualiza la app.';

  @override
  String get serverOlderNote =>
      'Más antiguo que esta app: faltan cosas hasta que se actualice';

  @override
  String get serverAppOlderNote => 'Más nuevo que esta app: actualiza la app';

  @override
  String connectTitle(String host) {
    return '¿Usar $host?';
  }

  @override
  String get connectInvite => 'Te han invitado a un hogar allí.';

  @override
  String connectBody(String current) {
    return 'Es un servidor de mitlist. La app lo usará en lugar de $current.';
  }

  @override
  String get connectBodyFirst => 'Es un servidor de mitlist. La app lo usará.';

  @override
  String connectSignedIn(String current) {
    return 'Se cerrará tu sesión de $current en este teléfono. Lo que tienes allí se queda allí.';
  }

  @override
  String connectGuest(String current) {
    return 'Usas $current sin cuenta, así que después no podrás volver a tus listas de allí.';
  }

  @override
  String connectNeedsHttps(String url) {
    return 'La app del teléfono solo usa direcciones que empiezan por https://. Abre $url en el navegador del teléfono.';
  }

  @override
  String get connectButton => 'Conectar';

  @override
  String get connectPhoneTitle => 'mitlist en tu teléfono';

  @override
  String get connectPhoneScan =>
      'Instala la app mitlist desde el App Store o Google Play. Después escanea esto con la cámara del teléfono.';

  @override
  String get connectPhoneScanHttp =>
      'Escanea esto con la cámara del teléfono para abrir mitlist en su navegador. La app necesita una dirección que empiece por https://.';

  @override
  String get connectPhoneHere =>
      'Instala la app mitlist desde el App Store o Google Play, vuelve aquí y ábrela. Usará este servidor.';

  @override
  String get connectStayInBrowser => 'Seguir en el navegador';

  @override
  String get serverScanButton => 'Escanear un código';

  @override
  String get serverStatusTitle => 'Tu servidor';

  @override
  String get serverStatusAllWell => 'Todo va bien.';

  @override
  String serverStatusToLookAt(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cosas te necesitan.',
      one: 'Una cosa te necesita.',
    );
    return '$_temp0';
  }

  @override
  String get serverStatusOnlyYou => 'Solo tú ves esta página.';

  @override
  String get serverStatusFailed => 'No se pudo consultar el servidor.';

  @override
  String get serverBackupNow => 'Hacer copia ahora';

  @override
  String get serverBackupStarted => 'Copia iniciada.';

  @override
  String get serverBackupRefused =>
      'La copia no pudo empezar. ./mitlist backup en el servidor dice por qué.';

  @override
  String get serverCheckAddress => 'Dirección';

  @override
  String serverAddressOk(String url) {
    return 'mitlist se abre en $url.';
  }

  @override
  String serverAddressUnreachable(String url) {
    return 'El servidor no puede abrir $url. Si se abre en un teléfono sin wifi, todo va bien. Si no, revisa MITLIST_URL.';
  }

  @override
  String serverAddressOther(String url) {
    return 'Otra cosa responde en $url. Revisa MITLIST_URL y adónde apunta la dirección.';
  }

  @override
  String get serverCheckHttps => 'HTTPS';

  @override
  String get serverHttpsNone =>
      'Desactivado. La app, la cámara y las notificaciones lo necesitan. Tailscale es lo más rápido.';

  @override
  String get serverHttpsBad =>
      'El certificado no es válido. Mira el proxy o el túnel que lo crea.';

  @override
  String serverHttpsSoon(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other:
          'El certificado caduca en $days días y no se ha renovado. Mira qué lo crea.',
      one:
          'El certificado caduca mañana y no se ha renovado. Mira qué lo crea.',
    );
    return '$_temp0';
  }

  @override
  String get serverCheckLive => 'Cambios en directo';

  @override
  String get serverLiveOk =>
      'Los cambios llegan enseguida a los otros teléfonos.';

  @override
  String get serverLiveBuffered =>
      'El proxy de delante retiene los cambios. Desactiva su búfer de respuestas.';

  @override
  String get serverCheckDatabase => 'Base de datos';

  @override
  String serverDatabaseOk(String size) {
    return 'Funciona, $size.';
  }

  @override
  String get serverDatabaseDown =>
      'No funciona. Ejecuta ./mitlist doctor en el servidor.';

  @override
  String get serverCheckStorage => 'Fotos y disco';

  @override
  String serverStorageOk(String size) {
    return '$size libres.';
  }

  @override
  String serverStorageLow(String size) {
    return 'Solo quedan $size libres. Haz sitio en el servidor.';
  }

  @override
  String get serverStorageS3 => 'En tu almacenamiento S3.';

  @override
  String get serverStorageOff =>
      'No se pueden guardar fotos. Ejecuta ./mitlist doctor en el servidor.';

  @override
  String get serverCheckBackup => 'Copias de seguridad';

  @override
  String serverBackupOk(String when, String size) {
    return 'La última, $when, $size. Copia de vez en cuando la carpeta backups a otro equipo.';
  }

  @override
  String get serverBackupRunning => 'Haciéndose ahora.';

  @override
  String get serverBackupNone => 'Aún ninguna. La primera se hace esta noche.';

  @override
  String serverBackupOld(String when) {
    return 'La última es del $when. Haz una ahora para ver qué falla.';
  }

  @override
  String get serverBackupFailed =>
      'La última falló. ./mitlist backup en el servidor dice por qué.';

  @override
  String get serverBackupOff =>
      'Desactivadas. Si falla el disco, se pierde todo.';

  @override
  String get serverCheckVersion => 'Versión';

  @override
  String serverVersionCurrent(String version) {
    return '$version, la más nueva.';
  }

  @override
  String serverVersionNewer(String version, String latest) {
    return '$version. Ya está la $latest: ejecuta ./mitlist update en el servidor.';
  }

  @override
  String get serverCheckClock => 'Reloj';

  @override
  String serverClockWrong(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other:
          '$minutes minutos de diferencia: fallan los inicios de sesión y los avisos. Activa la hora automática en el servidor.',
      one:
          'Un minuto de diferencia: fallan los inicios de sesión y los avisos. Activa la hora automática en el servidor.',
    );
    return '$_temp0';
  }

  @override
  String get serverCheckMail => 'Correo';

  @override
  String get serverMailOff =>
      'Desactivado. Una contraseña olvidada solo se restablece en el servidor.';

  @override
  String get serverMailFailed =>
      'El servidor de correo lo rechaza. Revisa las líneas SMTP en .env.';

  @override
  String get serverCheckPhonePush => 'Notificaciones en el teléfono';

  @override
  String get serverPhonePushOff =>
      'Desactivadas. PUSH_RELAY_URL en .env las activa; la guía dice cómo.';

  @override
  String get serverPhonePushDown =>
      'El relé no responde ahora mismo. No hagas nada salvo que dure.';

  @override
  String get serverCheckWebPush => 'Notificaciones del navegador';

  @override
  String get serverNeedsHttps => 'Desactivadas hasta que haya HTTPS.';

  @override
  String serverMailDown(String when, String why) {
    return 'No ha salido ningún correo desde el $when. $why';
  }

  @override
  String serverPushDown(String when, String why) {
    return 'Las notificaciones no salen desde el $when. $why';
  }

  @override
  String serverStorageDown(String when, String why) {
    return 'Las fotos no se guardan desde el $when. $why';
  }

  @override
  String get serverCheckSignin => 'Google y Apple';

  @override
  String serverSigninDown(String provider, String when, String why) {
    return 'Nadie puede entrar con $provider desde el $when. $why';
  }

  @override
  String get serverCheckPeople => 'Acceso';

  @override
  String serverPeopleGuests(String when) {
    return 'Desde el $when casi nadie entra como invitado. Pruébalo en un teléfono.';
  }

  @override
  String serverPeopleSignin(String when) {
    return 'Desde el $when casi nadie consigue entrar. Pruébalo tú.';
  }

  @override
  String serverPeopleCodes(String when) {
    return 'Desde el $when casi nadie lo consigue con un código por correo. Comprueba que los correos llegan, también al spam.';
  }

  @override
  String serverPeoplePhotos(String when) {
    return 'Desde el $when casi no llega ninguna foto. Prueba a añadir una.';
  }

  @override
  String serverPeoplePushes(String when) {
    return 'Desde el $when casi ninguna notificación llega a un teléfono. Ejecuta ./mitlist doctor en el servidor.';
  }

  @override
  String get serverCheckJobs => 'Lo que hace solo';

  @override
  String serverJobFailing(String job, String when) {
    return '$job no funciona desde el $when. El registro del servidor dice por qué.';
  }

  @override
  String get serverCheckHelpers => 'Otros servicios';

  @override
  String serverHelperGuestCheck(String when, String why) {
    return 'No se puede comprobar a los nuevos invitados desde el $when, así que ninguno entra. $why';
  }

  @override
  String serverHelperRecipes(String when, String why) {
    return 'Algunos enlaces de recetas no se pueden leer desde el $when. $why';
  }

  @override
  String serverHelperRates(String when, String why) {
    return 'Sin tipos de cambio desde el $when. $why';
  }

  @override
  String serverHelperReports(String when, String why) {
    return 'Los informes de errores no llegan desde el $when. $why';
  }

  @override
  String serverHelperWidgets(String when, String why) {
    return 'Los widgets del iPhone no se actualizan desde el $when. $why';
  }

  @override
  String get serverWhyKey =>
      'No acepta la clave o la contraseña: pon una nueva en .env.';

  @override
  String get serverWhyAccount =>
      'La cuenta está pausada o no tiene permiso: échale un vistazo.';

  @override
  String get serverWhyLimit => 'Se agotó el límite, o el disco está lleno.';

  @override
  String get serverWhySilent => 'No responde. No hagas nada salvo que dure.';

  @override
  String get serverWhyDoctor => 'Ejecuta ./mitlist doctor en el servidor.';

  @override
  String get serverCheckSignup => 'Cuentas nuevas';

  @override
  String get serverSignupOpen =>
      'Cualquiera que abra la dirección puede crear una.';

  @override
  String get serverSignupInvite => 'Solo para quien tenga invitación.';

  @override
  String get serverSignupClosed => 'Nadie nuevo puede crear una.';

  @override
  String get serverCheckOn => 'Activado.';

  @override
  String get serverCheckOff => 'Desactivado.';

  @override
  String get serverCheckUnknown => 'No se pudo comprobar ahora.';

  @override
  String get outboxOpThankForChore => 'Dar las gracias';

  @override
  String get choreNoteEmpty => '¿Qué hay que hacer en casa?';

  @override
  String choreNoteMine(String chores) {
    return 'Hoy te toca: $chores.';
  }

  @override
  String choreNoteStill(String chores) {
    return 'Todavía tienes: $chores.';
  }

  @override
  String choreNoteJust(String chores) {
    return 'Solo te falta: $chores.';
  }

  @override
  String get choreNoteFinished => 'Por hoy has terminado.';

  @override
  String get choreNoteNothing => 'Hoy no te toca nada.';

  @override
  String get choreNoteCalm => 'Hoy no hay nada que hacer.';

  @override
  String choreNoteHas(String name, String chores) {
    return 'A $name le toca: $chores.';
  }

  @override
  String choreNoteOn(String name, String chores) {
    return '$name está con: $chores.';
  }

  @override
  String choreNoteDid(String name, String chores) {
    return 'Hecho por $name: $chores.';
  }

  @override
  String choreNoteFree(String name) {
    return 'A $name hoy no le toca nada.';
  }

  @override
  String choreNoteAnyone(String chores) {
    return 'Para quien quiera: $chores.';
  }

  @override
  String choreNoteAwayDay(int count, String name, String day, String chores) {
    return '$name no está hasta el $day. Te encargas tú: $chores.';
  }

  @override
  String choreNoteAwayDate(int count, String name, String date, String chores) {
    return '$name no está hasta el $date. Te encargas tú: $chores.';
  }

  @override
  String choreNoteOthers(int open, int done) {
    String _temp0 = intl.Intl.pluralLogic(
      done,
      locale: localeName,
      other: '$done hechas',
      one: '1 hecha',
    );
    return 'Los demás: $open por hacer, $_temp0.';
  }

  @override
  String choreNoteOthersOpen(int open) {
    return 'Los demás: $open por hacer.';
  }

  @override
  String get choreNoteOthersDone => 'Los demás han terminado.';

  @override
  String get choreNoteOthersFree => 'A los demás hoy no les toca nada.';

  @override
  String choreNoteThanks(String name, String chores) {
    return '$name te da las gracias: $chores';
  }

  @override
  String choreNoteAnd(String first, String last, String sound) {
    String _temp0 = intl.Intl.selectLogic(
      sound,
      {
        'i': '$first e $last',
        'other': '$first y $last',
      },
    );
    return '$_temp0';
  }

  @override
  String choreNoteMore(int count) {
    return '$count más';
  }

  @override
  String get choreNoteHint =>
      'Toca para tachar. Arrastra para pasarlo. Mantén pulsado para más.';

  @override
  String get choreNoteHintAlone => 'Toca para tachar. Mantén pulsado para más.';

  @override
  String get choreThanks => 'Gracias';

  @override
  String choreThanksFor(String name, String chore) {
    return 'Dar las gracias a $name: $chore';
  }

  @override
  String choreNoteParts(int done, int total) {
    return '$done de $total subtareas hechas';
  }

  @override
  String choreNoteGive(String name) {
    return 'Pasar a $name';
  }

  @override
  String get choreNoteOpen => 'Más';

  @override
  String get chorePiled => 'Se ha acumulado un poco.';

  @override
  String choreDidFor(String name, String other) {
    return '$name, por $other';
  }

  @override
  String choreDidForYou(String name) {
    return '$name, por ti';
  }

  @override
  String choreYouDidFor(String other) {
    return 'Tú, por $other';
  }

  @override
  String choreThanksFrom(String names) {
    return 'Gracias de $names';
  }

  @override
  String get choreLatelyEmpty => 'Todavía nada.';

  @override
  String get choreWhyRoundYou => 'Va por turnos y ahora te toca a ti.';

  @override
  String get choreComingEmpty => 'No hay nada más previsto.';

  @override
  String get choreWhoAlwaysYou => 'Siempre tú';

  @override
  String chorePutOutOn(String day) {
    return 'Sacar el $day';
  }

  @override
  String get choreSuppliesLead => 'Productos:';

  @override
  String get choreAddSupply => 'Añadir un producto';
}
