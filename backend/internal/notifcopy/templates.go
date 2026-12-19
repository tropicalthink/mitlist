package notifcopy

import (
	"strconv"
	"strings"

	"github.com/mitlist-app/mitlist/internal/models"
)

// messagesFor picks the messages for c and their arguments, as
// resolveNotificationText in the app does.
func messagesFor(m messages, c models.NotificationCopy, language string) (titleMessage, bodyMessage string, args map[string]string, ok bool) {
	value := func(key string) string { return strings.TrimSpace(c.Params[key]) }
	count := func(key string) (int, bool) {
		n, err := strconv.Atoi(value(key))
		return n, err == nil
	}
	actor, group := value("actor_name"), value("group_name")

	switch c.Template {
	case models.NotificationTemplateChoreDueSoon:
		if chore := value("chore_name"); chore != "" {
			return m.notificationChoreDueSoonTitle, m.notificationChoreDueSoonBody, map[string]string{"choreName": chore}, true
		}
	case models.NotificationTemplateChoreDueToday:
		if chore := value("chore_name"); chore != "" {
			return m.notificationChoreDueTodayTitle, m.notificationChoreDueTodayBody, map[string]string{"choreName": chore}, true
		}
	case models.NotificationTemplateChoreOverdue:
		if chore := value("chore_name"); chore != "" {
			return m.notificationChoreOverdueTitle, m.notificationChoreOverdueBody, map[string]string{"choreName": chore}, true
		}
	case models.NotificationTemplateChoresToday:
		if chores := value("chore_names"); chores != "" {
			return m.notificationChoresTodayTitle, m.notificationChoresTodayBody, map[string]string{"chores": chores}, true
		}
	case models.NotificationTemplateListItemsAdded:
		list, item, itemNames := value("list_name"), value("last_item_name"), value("item_names")
		n, isCount := count("item_count")
		if actor == "" || list == "" || item == "" || group == "" || !isCount || n <= 0 {
			break
		}
		// A big household's hourly digest can carry several people's
		// additions (plans/067).
		others, _ := count("other_actors")
		args := map[string]string{
			"actorName": actor, "itemName": item, "listName": list, "groupName": group,
			"count": strconv.Itoa(n), "itemNames": itemNames, "others": strconv.Itoa(others),
		}
		switch {
		case others > 0 && itemNames != "":
			return m.notificationListUpdatedTitle, m.notificationListUpdatedSeveralNamesBody, args, true
		case others > 0:
			return m.notificationListUpdatedTitle, m.notificationListUpdatedSeveralBody, args, true
		case n == 1:
			return m.notificationListUpdatedTitle, m.notificationListUpdatedOneBody, args, true
		case itemNames != "":
			return m.notificationListUpdatedTitle, m.notificationListUpdatedManyNamesBody, args, true
		default:
			return m.notificationListUpdatedTitle, m.notificationListUpdatedManyBody, args, true
		}
	case models.NotificationTemplateExpenseCreated:
		if expense := value("expense_name"); actor != "" && expense != "" && group != "" {
			return m.notificationExpenseCreatedTitle, m.notificationExpenseCreatedBody,
				map[string]string{"actorName": actor, "expenseName": expense, "groupName": group}, true
		}
	case models.NotificationTemplateRecurringExpenseCreated:
		if expense := value("expense_name"); expense != "" {
			return m.notificationRecurringExpenseTitle, m.notificationRecurringExpenseBody,
				map[string]string{"expenseName": expense}, true
		}
	case models.NotificationTemplateRecurringExpensePaused:
		expense := value("expense_name")
		if expense == "" {
			break
		}
		body := m.notificationRecurringExpensePausedMemberLeft
		if value("reason") == "currency" {
			body = m.notificationRecurringExpensePausedCurrency
		}
		return m.notificationRecurringExpensePausedTitle, body, map[string]string{"expense": expense}, true
	case models.NotificationTemplateSettlementPaidYou, models.NotificationTemplateSettlementYouPaid,
		models.NotificationTemplateSettlementConfirmed, models.NotificationTemplateSettlementDeclined:
		amount := money(value("amount"), value("amount_minor"), value("currency"), language)
		if actor == "" || amount == "" || group == "" {
			break
		}
		args := map[string]string{"actorName": actor, "amount": amount, "groupName": group}
		switch c.Template {
		case models.NotificationTemplateSettlementPaidYou:
			return m.notificationSettlementRequestTitle, m.notificationSettlementPaidYouBody, args, true
		case models.NotificationTemplateSettlementYouPaid:
			return m.notificationSettlementRequestTitle, m.notificationSettlementYouPaidBody, args, true
		case models.NotificationTemplateSettlementConfirmed:
			return m.notificationSettlementConfirmedTitle, m.notificationSettlementConfirmedBody, args, true
		default:
			return m.notificationSettlementDeclinedTitle, m.notificationSettlementDeclinedBody, args, true
		}
	case models.NotificationTemplateSettlementMemberLeft:
		amount := money(value("amount"), value("amount_minor"), value("currency"), language)
		if other := value("other_name"); actor != "" && other != "" && amount != "" && group != "" {
			return m.notificationSettlementRequestTitle, m.notificationSettlementMemberLeftBody,
				map[string]string{"actorName": actor, "otherName": other, "amount": amount, "groupName": group}, true
		}
	case models.NotificationTemplateStayEndingYou:
		if group != "" {
			return m.notificationStayEndingYouTitle, m.notificationStayEndingYouBody,
				map[string]string{"groupName": group}, true
		}
	case models.NotificationTemplateStayEndingHousemate:
		if actor != "" && group != "" {
			return m.notificationStayEndingHousemateTitle, m.notificationStayEndingHousemateBody,
				map[string]string{"actorName": actor, "groupName": group}, true
		}
	case models.NotificationTemplateMovedOutAsked:
		if date := shortDate(value("leaves_on"), language); actor != "" && group != "" && date != "" {
			return m.notificationMovedOutTitle, m.notificationMovedOutBody,
				map[string]string{"actorName": actor, "groupName": group, "date": date}, true
		}
	case models.NotificationTemplateMemberClaimAsked:
		if guest := value("guest_name"); actor != "" && guest != "" && group != "" {
			return m.notificationMemberClaimTitle, m.notificationMemberClaimBody,
				map[string]string{"actorName": actor, "guestName": guest, "groupName": group}, true
		}
	case models.NotificationTemplateMemberClaimYou:
		if actor != "" && group != "" {
			return m.notificationMemberClaimYouTitle, m.notificationMemberClaimYouBody,
				map[string]string{"actorName": actor, "groupName": group}, true
		}
	case models.NotificationTemplateMealPlanChanged:
		if actor != "" && group != "" {
			return m.notificationMealPlanTitle, m.notificationMealPlanBody,
				map[string]string{"actorName": actor, "groupName": group}, true
		}
	case models.NotificationTemplateMealPlanChangedDigest:
		n, isCount := count("change_count")
		if actor == "" || group == "" || !isCount || n <= 1 {
			break
		}
		itemNames := value("item_names")
		args := map[string]string{"actorName": actor, "count": strconv.Itoa(n), "groupName": group, "itemNames": itemNames}
		if itemNames == "" {
			return m.notificationMealPlanTitle, m.notificationMealPlanDigestBody, args, true
		}
		return m.notificationMealPlanTitle, m.notificationMealPlanDigestNamesBody, args, true
	case models.NotificationTemplateExpensesCreatedDigest:
		n, isCount := count("expense_count")
		if actor == "" || group == "" || !isCount || n <= 1 {
			break
		}
		expenseNames := value("expense_names")
		args := map[string]string{"actorName": actor, "count": strconv.Itoa(n), "groupName": group, "expenseNames": expenseNames}
		if expenseNames == "" {
			return m.notificationExpensesDigestTitle, m.notificationExpensesDigestBody, args, true
		}
		return m.notificationExpensesDigestTitle, m.notificationExpensesDigestNamesBody, args, true
	case models.NotificationTemplateWeeklyDigest:
		n, isCount := count("activity_count")
		if !isCount || n < 0 {
			break
		}
		args := map[string]string{"count": strconv.Itoa(n), "groupName": group}
		// Copy from a server that named no household.
		if group == "" {
			return m.notificationWeeklyDigestTitle, m.notificationWeeklyDigestBody, args, true
		}
		return m.notificationWeeklyDigestTitle, m.notificationWeeklyDigestGroupBody, args, true
	case models.NotificationTemplateWeeklyWeek:
		body, ok := weekStoryBody(m, c.Params, language)
		if !ok {
			break
		}
		title := m.weekStoryTitle
		if group != "" {
			title = m.weekStoryGroupTitle
		}
		// The body is already in words; it is shown as written.
		return title, "{body}", map[string]string{"body": body, "groupName": group}, true
	case models.NotificationTemplatePinwallReminder:
		// A note can be just a photo: no text, still a reminder. The note's
		// text is shown as written, never read as a message.
		if content := value("content"); content != "" {
			return m.notificationPinwallReminderTitle, "{content}", map[string]string{"content": content}, true
		}
		return m.notificationPinwallReminderTitle, m.pinwallPhotoNote, nil, true
	case models.NotificationTemplateListReminder:
		if list := value("list_name"); list != "" {
			n, _ := count("item_count")
			return m.notificationListReminderTitle, m.notificationListReminderBody,
				map[string]string{"listName": list, "count": strconv.Itoa(n)}, true
		}
	}
	return "", "", nil, false
}
