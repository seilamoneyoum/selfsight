import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:selfsight/domain/entities/goal/category.dart';
import 'package:selfsight/domain/entities/goal/goal.dart';
import 'package:selfsight/domain/entities/goal/progress.dart';
import 'package:selfsight/domain/entities/task/frequency.dart';
import 'package:selfsight/domain/entities/task/task.dart';
import 'package:selfsight/domain/entities/vision_board/vision_board.dart';
import 'package:selfsight/presentation/app/app_setup.dart';
import 'package:selfsight/presentation/view/daily_tasks/daily_tasks_viewmodel.dart';
import 'package:selfsight/presentation/view/goal/task/task_helpers.dart';
import 'package:selfsight/services/goal_service.dart';
import 'package:selfsight/services/task_service.dart';
import 'package:selfsight/services/vision_board_service.dart';

class MockGoalService extends Mock implements GoalService {}

class MockTaskService extends Mock implements TaskService {}

class MockVisionBoardService extends Mock implements VisionBoardService {}

class MockVisionBoard extends Mock implements VisionBoard {}

class FakeTask extends Fake implements Task {}

void main() {
  late MockGoalService mockGoalService;
  late MockTaskService mockTaskService;
  late MockVisionBoardService mockVisionBoardService;

  setUpAll(() {
    registerFallbackValue(FakeTask());
  });

  setUp(() {
    mockGoalService = MockGoalService();
    mockTaskService = MockTaskService();
    mockVisionBoardService = MockVisionBoardService();

    locator.registerSingleton<GoalService>(mockGoalService);
    locator.registerSingleton<TaskService>(mockTaskService);
    locator.registerSingleton<VisionBoardService>(mockVisionBoardService);

    when(() => mockTaskService.updateTask(any()))
        .thenAnswer((_) async => Future.value());
  });

  tearDown(() {
    locator.reset();
  });

  // --- Shared test data ------------------------------------------------

  const testGoalId = 'goal_123';

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final tenDaysAgo = today.subtract(const Duration(days: 10));

  Goal buildGoal({DateTime? startDate}) => Goal(
        id: testGoalId,
        title: 'Test Goal',
        progress: Progress(
          isAccomplished: false,
          startDate: startDate,
        ),
        category: Category.personalGrowth,
        createAt: today.toIso8601String(),
      );

  Task buildTask({
    required String id,
    int target = 1,
    Map<String, int>? progressLog,
  }) =>
      Task(
        id: id,
        goalId: testGoalId,
        name: 'Task $id',
        frequency: Frequency(
          unit: Unit.count,
          amount: Amount.day,
          days: Day.values, // always visible, regardless of weekday
          time: target,
        ),
        progressLog: progressLog ?? {},
      );

  void stubServices({
    required Goal goal,
    required List<Task> tasks,
    VisionBoard? visionBoard,
  }) {
    when(() => mockGoalService.getGoalById(testGoalId))
        .thenAnswer((_) async => goal);
    when(() => mockTaskService.getTasksByGoalId(testGoalId))
        .thenAnswer((_) async => tasks);
    when(() => mockVisionBoardService.getVisionBoardByGoalId(testGoalId))
        .thenAnswer((_) async => visionBoard);
  }

  // -----------------------------------------------------------------------

  group('initial state', () {
    test('given a new view model, when created, then selected date is today',
        () {
      // Arrange
      final viewModel = DailyTasksViewModel(goalId: testGoalId);

      // Act / Assert
      expect(viewModel.dateNavigatorLogic.selectedDate, today);
    });

    test(
        'given no loaded goal, when checking previous date, then it is allowed',
        () {
      // Arrange
      final viewModel = DailyTasksViewModel(goalId: testGoalId);

      // Act / Assert
      expect(viewModel.dateNavigatorLogic.canGoToPreviousDate, isTrue);
    });

    test('given today is selected, when checking next date, then it is blocked',
        () {
      // Arrange
      final viewModel = DailyTasksViewModel(goalId: testGoalId);

      // Act / Assert
      expect(viewModel.dateNavigatorLogic.canGoToNextDate, isFalse);
    });
  });

  group('load', () {
    test('given mixed tasks, when loaded, then they are split by completion',
        () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      final incompleteTask = buildTask(id: '2', target: 1);
      final completeTask = buildTask(
        id: '1',
        target: 1,
        progressLog: {progressKeyFor(today, Amount.day): 1},
      );
      final mockVisionBoard = MockVisionBoard();
      when(() => mockVisionBoard.snapshotPath).thenReturn('some/path.png');

      stubServices(
        goal: goal,
        tasks: [incompleteTask, completeTask],
        visionBoard: mockVisionBoard,
      );

      final viewModel = DailyTasksViewModel(goalId: testGoalId);

      // Act
      await viewModel.load();

      // Assert
      expect(viewModel.goal, goal);
      expect(viewModel.visionBoardSnapshotPath, 'some/path.png');
      expect(viewModel.incompleteTasks.map((t) => t.id), ['2']);
      expect(viewModel.completedTasks.map((t) => t.id), ['1']);
      verify(() => mockGoalService.getGoalById(testGoalId)).called(1);
    });

    test('given unsorted tasks, when loaded, then they are sorted by id',
        () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      final taskB = buildTask(id: 'b', target: 5); // incomplete
      final taskA = buildTask(id: 'a', target: 5); // incomplete
      stubServices(goal: goal, tasks: [taskB, taskA]);

      final viewModel = DailyTasksViewModel(goalId: testGoalId);

      // Act
      await viewModel.load();

      // Assert
      expect(viewModel.incompleteTasks.map((t) => t.id), ['a', 'b']);
    });

    test('given a goal without tasks, when loaded, then view model is not busy',
        () async {
      // Arrange
      final goal = buildGoal();
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);

      // Act
      await viewModel.load();

      // Assert
      expect(viewModel.isBusy, isFalse);
    });
  });

  group('date bounds', () {
    test(
        'given start date is today, when checking previous date, then it is blocked',
        () async {
      // Arrange
      final goal = buildGoal(startDate: today);
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load();

      // Act / Assert
      expect(viewModel.dateNavigatorLogic.canGoToPreviousDate, isFalse);
    });

    test(
        'given an earlier start date, when checking previous date, then it is allowed',
        () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load();

      // Act / Assert
      expect(viewModel.dateNavigatorLogic.canGoToPreviousDate, isTrue);
    });
  });

  group('goToPreviousDate', () {
    test(
        'given a date within bounds, when going back, then previous day is loaded',
        () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load(); // initial load call #1

      // Act
      await viewModel.dateNavigatorLogic.goToPreviousDate();

      // Assert
      expect(viewModel.dateNavigatorLogic.selectedDate,
          today.subtract(const Duration(days: 1)));
      verify(() => mockGoalService.getGoalById(testGoalId)).called(2);
    });

    test('given the start date, when going back, then date is unchanged',
        () async {
      // Arrange
      final goal = buildGoal(startDate: today);
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load(); // call #1

      // Act
      await viewModel.dateNavigatorLogic.goToPreviousDate();

      // Assert
      expect(viewModel.dateNavigatorLogic.selectedDate, today);
      verify(() => mockGoalService.getGoalById(testGoalId)).called(1);
    });

    test('given loaded tasks, when going back, then tasks are persisted',
        () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      final task = buildTask(id: '1', target: 1);
      stubServices(goal: goal, tasks: [task]);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load();

      // Act
      await viewModel.dateNavigatorLogic.goToPreviousDate();

      // Assert
      verify(() => mockTaskService.updateTask(any())).called(greaterThan(0));
    });
  });

  group('goToNextDate', () {
    test('given today is selected, when going forward, then date is unchanged',
        () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load(); // call #1

      // Act
      await viewModel.dateNavigatorLogic.goToNextDate();

      // Assert
      expect(viewModel.dateNavigatorLogic.selectedDate, today);
      verify(() => mockGoalService.getGoalById(testGoalId)).called(1);
    });

    test('given a past date, when going forward, then today is selected',
        () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load();
      await viewModel.dateNavigatorLogic.goToPreviousDate();

      // Act
      await viewModel.dateNavigatorLogic.goToNextDate();

      // Assert
      expect(viewModel.dateNavigatorLogic.selectedDate, today);
      expect(viewModel.dateNavigatorLogic.canGoToNextDate, isFalse);
    });
  });

  group('goToDate', () {
    test('given a date before start, when selected, then start date is used',
        () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load();

      // Act
      await viewModel.dateNavigatorLogic
          .goToDate(tenDaysAgo.subtract(const Duration(days: 5)));

      // Assert
      expect(viewModel.dateNavigatorLogic.selectedDate, tenDaysAgo);
    });

    test('given a future date, when selected, then today is used', () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load();

      // Act
      await viewModel.dateNavigatorLogic
          .goToDate(today.add(const Duration(days: 3)));

      // Assert
      expect(viewModel.dateNavigatorLogic.selectedDate, today);
    });

    test('given the current date, when selected, then nothing is reloaded',
        () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load(); // call #1

      // Act
      await viewModel.dateNavigatorLogic.goToDate(today);

      // Assert
      verify(() => mockGoalService.getGoalById(testGoalId)).called(1);
    });

    test('given a valid date, when selected, then it is loaded', () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      stubServices(goal: goal, tasks: []);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load(); // call #1
      final targetDate = today.subtract(const Duration(days: 3));

      // Act
      await viewModel.dateNavigatorLogic.goToDate(targetDate);

      // Assert
      expect(viewModel.dateNavigatorLogic.selectedDate, targetDate);
      verify(() => mockGoalService.getGoalById(testGoalId)).called(2);
    });
  });

  group('adjustProgress', () {
    Future<DailyTasksViewModel> loadViewModel(List<Task> tasks) async {
      final store = {for (final t in tasks) t.id: t};
      stubServices(goal: buildGoal(startDate: tenDaysAgo), tasks: []);
      when(() => mockTaskService.getTasksByGoalId(testGoalId))
          .thenAnswer((_) async => store.values.toList());
      when(() => mockTaskService.updateTask(any())).thenAnswer((inv) async {
        final task = inv.positionalArguments.first as Task;
        store[task.id] = task;
      });
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load();
      return viewModel;
    }

    test(
        'given an incomplete task, when target is reached, then it is completed',
        () async {
      final viewModel = await loadViewModel([buildTask(id: '1')]);

      await viewModel.adjustProgress(viewModel.incompleteTasks.first, 1);

      expect(viewModel.incompleteTasks, isEmpty);
      expect(viewModel.completedTasks.map((t) => t.id), ['1']);
    });

    test('given a completed task, when decremented, then it is incomplete',
        () async {
      final viewModel = await loadViewModel([
        buildTask(id: '1', progressLog: {progressKeyFor(today, Amount.day): 1}),
      ]);

      await viewModel.adjustProgress(viewModel.completedTasks.first, -1);

      expect(viewModel.completedTasks, isEmpty);
      expect(viewModel.incompleteTasks.map((t) => t.id), ['1']);
    });

    test('given progress of one, when decremented, then log entry is removed',
        () async {
      final key = progressKeyFor(today, Amount.day);
      final viewModel = await loadViewModel([
        buildTask(id: '1', target: 2, progressLog: {key: 1}),
      ]);

      await viewModel.adjustProgress(viewModel.incompleteTasks.first, -1);

      expect(viewModel.incompleteTasks.first.progressLog, isNot(contains(key)));
    });

    test('given a task at target, when incremented, then it stays at target',
        () async {
      final viewModel = await loadViewModel([
        buildTask(id: '1', progressLog: {progressKeyFor(today, Amount.day): 1}),
      ]);

      await viewModel.adjustProgress(viewModel.completedTasks.first, 1);

      expect(viewModel.progressFor(viewModel.completedTasks.first), 1);
    });

    test('given an unknown task, when adjusted, then lists stay empty',
        () async {
      final viewModel = await loadViewModel([]);

      await viewModel.adjustProgress(buildTask(id: 'ghost'), 1);

      expect(viewModel.incompleteTasks, isEmpty);
      expect(viewModel.completedTasks, isEmpty);
    });

    test(
        'given a completed task, when date changes back, then it stays completed',
        () async {
      final viewModel = await loadViewModel([buildTask(id: '1')]);
      await viewModel.adjustProgress(viewModel.incompleteTasks.first, 1);

      await viewModel.dateNavigatorLogic.goToPreviousDate();
      await viewModel.dateNavigatorLogic.goToNextDate();

      expect(viewModel.completedTasks.map((t) => t.id), ['1']);
      expect(viewModel.incompleteTasks, isEmpty);
    });

    test('given two dates, when each is adjusted, then values stay separate',
        () async {
      final viewModel = await loadViewModel([buildTask(id: '1', target: 3)]);
      await viewModel.adjustProgress(viewModel.incompleteTasks.first, 2);

      await viewModel.dateNavigatorLogic.goToPreviousDate();
      expect(viewModel.progressFor(viewModel.incompleteTasks.first), 0);
      await viewModel.adjustProgress(viewModel.incompleteTasks.first, 1);

      await viewModel.dateNavigatorLogic.goToNextDate();
      expect(viewModel.progressFor(viewModel.incompleteTasks.first), 2);
    });

    test('given several tasks, when all are completed, then all are listed',
        () async {
      final viewModel =
          await loadViewModel([buildTask(id: '1'), buildTask(id: '2')]);

      for (final task in [...viewModel.incompleteTasks]) {
        await viewModel.adjustProgress(task, 1);
      }

      expect(viewModel.completedTasks.map((t) => t.id), ['1', '2']);
    });
  });

  group('dispose', () {
    test('given loaded tasks, when disposed, then all tasks are persisted',
        () async {
      // Arrange
      final goal = buildGoal(startDate: tenDaysAgo);
      final incompleteTask = buildTask(id: '1', target: 1);
      final completeTask = buildTask(
        id: '2',
        target: 1,
        progressLog: {progressKeyFor(today, Amount.day): 1},
      );
      stubServices(goal: goal, tasks: [incompleteTask, completeTask]);
      final viewModel = DailyTasksViewModel(goalId: testGoalId);
      await viewModel.load();

      // Act
      viewModel.dispose();
      await Future<void>.delayed(Duration.zero);

      // Assert
      verify(() => mockTaskService.updateTask(any())).called(2);
    });
  });
}
