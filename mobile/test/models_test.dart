import 'package:flutter_test/flutter_test.dart';
import 'package:ledgerfly/api/models.dart';
import 'package:ledgerfly/features/transactions/outbox.dart';
import 'package:ledgerfly/shared/format.dart';

void main() {
  const currency = {'id': '1', 'code': 'USD', 'name': 'US Dollar', 'decimal_places': 2};

  test('parses a transaction from the API shape', () {
    final transaction = Transaction.fromJson({
      'id': '5',
      'group_id': '4',
      'group_title': null,
      'type': 'withdrawal',
      'date': '2026-11-03',
      'description': 'Rickshaw',
      'source': {'id': '1', 'name': 'Wallet', 'type': 'asset'},
      'destination': {'id': '9', 'name': 'Rickshaw', 'type': 'expense'},
      'currency': currency,
      'amount': '60.00',
      'category': {'id': '2', 'name': 'Transport'},
      'tags': [
        {'id': '1', 'name': 'commute'},
      ],
      'notes': null,
    });

    expect(transaction.destination.name, 'Rickshaw');
    expect(transaction.category?.name, 'Transport');
    expect(transaction.tags, ['commute']);
    expect(transaction.date, DateTime(2026, 11, 3));
  });

  test('a bill is paid once every expected date has a payment', () {
    Bill bill(int payments) => Bill.fromJson({
      'id': '1',
      'name': 'Rent',
      'currency': currency,
      'amount_min': '1200.00',
      'amount_max': '1200.00',
      'repeat_freq': 'monthly',
      'next_expected_date': '2026-11-01',
      'expected_dates': ['2026-11-01'],
      'payments': List.filled(payments, {'transaction_id': '1'}),
    });

    expect(bill(0).isDue, isTrue);
    expect(bill(1).isPaid, isTrue);
  });

  test('formats money with sign and currency', () {
    expect(formatMoney('-60', 'USD'), '-\$60.00');
    expect(formatMoney('1250.5', 'USD', signed: true), '+\$1,250.50');
    expect(negate('60.00'), '-60.00');
    expect(negate('-60.00'), '60.00');
  });

  test('an offline entry survives being written and read back', () {
    const pending = Pending(ledgerId: '3', body: {'transactions': []}, receipt: '/tmp/receipt.jpg');
    final restored = Pending.fromJson(pending.toJson());

    expect(restored.ledgerId, '3');
    expect(restored.body, {'transactions': []});
    expect(restored.receipt, '/tmp/receipt.jpg');
  });

  test('an account keeps the details the edit form needs', () {
    final account = Account.fromJson({
      'id': 'a1',
      'name': 'Car loan',
      'type': 'liability',
      'active': true,
      'liability_type': 'loan',
      'liability_direction': 'owed',
      'interest': '7.5',
      'interest_period': 'yearly',
      'opening_balance': '120000.00',
      'opening_balance_date': '2026-01-01',
      'include_net_worth': false,
    });

    expect(account.role, 'loan');
    expect(account.liabilityDirection, 'owed');
    expect(account.interest, '7.5');
    expect(account.openingBalance, '120000.00');
    expect(account.includeNetWorth, isFalse);
  });

  test('a budget keeps its automatic amount settings', () {
    final budget = Budget.fromJson({
      'id': 'b1',
      'name': 'Groceries',
      'active': true,
      'auto_budget_type': 'rollover',
      'auto_budget_amount': '70000.00',
      'auto_budget_period': 'monthly',
      'auto_budget_currency': {'id': 'c1', 'code': 'BDT', 'decimal_places': 2},
    });

    expect(budget.autoType, 'rollover');
    expect(budget.autoAmount, '70000.00');
    expect(budget.autoCurrency?.code, 'BDT');
  });

  test('a rule group keeps its rules, conditions and actions', () {
    final group = RuleGroup.fromJson({
      'id': 'g1',
      'title': 'My rules',
      'active': true,
      'rules': [
        {
          'id': 'r1',
          'rule_group_id': 'g1',
          'title': 'Uber',
          'trigger_on': 'store',
          'strict': false,
          'stop_processing': true,
          'active': true,
          'triggers': [
            {'type': 'description_contains', 'value': 'Uber', 'negated': true},
          ],
          'actions': [
            {'type': 'set_category', 'value': 'Transport'},
          ],
        },
      ],
    });

    final rule = group.rules.single;
    expect(rule.strict, isFalse);
    expect(rule.triggers.single.negated, isTrue);
    expect(rule.actions.single.value, 'Transport');
    expect(rule.triggers.single.toJson(), {'type': 'description_contains', 'value': 'Uber', 'negated': true});
  });

  test('a transaction link keeps the other transaction and how it relates', () {
    final link = TransactionLink.fromJson({
      'id': 'l1',
      'link_type_id': 't1',
      'label': 'refunds',
      'group': {'id': 'g2', 'title': null, 'date': '2026-12-02'},
    });

    expect(link.label, 'refunds');
    expect(link.groupId, 'g2');
    expect(link.title, 'Transaction');
    expect(link.date, DateTime(2026, 12, 2));
  });

  test('a saved search keeps its name and query', () {
    final search = SavedSearch.fromJson({'id': 's1', 'name': 'Coffee', 'query': 'category:Food coffee'});

    expect(search.name, 'Coffee');
    expect(search.query, 'category:Food coffee');
  });
}
