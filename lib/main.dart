import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:audioplayers/audioplayers.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _NotificationService().init();
  runApp(const TaskManagerApp());
}

class SubTask {
  String title;
  bool done;

  SubTask({required this.title, this.done = false});

  Map<String, dynamic> toJson() => {'title': title, 'done': done};

  static SubTask fromJson(Map<String, dynamic> json) =>
      SubTask(title: json['title'] as String, done: json['done'] as bool);
}

class Task {
  int id;
  String title;
  bool done;
  DateTime? dueDate;
  List<SubTask> subtasks;

  Task({
    required this.id,
    required this.title,
    this.done = false,
    this.dueDate,
    List<SubTask>? subtasks,
  }) : subtasks = subtasks ?? [];

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'done': done,
    'dueDate': dueDate?.toIso8601String(),
    'subtasks': subtasks.map((s) => s.toJson()).toList(),
  };

  static Task fromJson(Map<String, dynamic> json) => Task(
    id: json['id'] as int,
    title: json['title'] as String,
    done: json['done'] as bool,
    dueDate: json['dueDate'] != null
        ? DateTime.parse(json['dueDate'] as String)
        : null,
    subtasks: (json['subtasks'] as List<dynamic>?)
        ?.map((e) => SubTask.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

class AlarmItem {
  int id;
  DateTime time;
  bool enabled;

  AlarmItem({required this.id, required this.time, this.enabled = true});

  Map<String, dynamic> toJson() => {
    'id': id,
    'time': time.toIso8601String(),
    'enabled': enabled,
  };

  static AlarmItem fromJson(Map<String, dynamic> json) => AlarmItem(
    id: json['id'] as int,
    time: DateTime.parse(json['time'] as String),
    enabled: json['enabled'] as bool,
  );
}

class TaskManagerApp extends StatelessWidget {
  const TaskManagerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Task Manager',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        textTheme: const TextTheme(
          titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          bodyMedium: TextStyle(fontSize: 16),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;

  static const List<Widget> _pages = <Widget>[TaskListPage(), ClockPage()];

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _pages.elementAt(_selectedIndex),
      bottomNavigationBar: BottomNavigationBar(
        items: const <BottomNavigationBarItem>[
          BottomNavigationBarItem(icon: Icon(Icons.list), label: 'Tasks'),
          BottomNavigationBarItem(
            icon: Icon(Icons.access_time),
            label: 'Clock',
          ),
        ],
        currentIndex: _selectedIndex,
        onTap: _onItemTapped,
      ),
    );
  }
}

class TaskListPage extends StatefulWidget {
  const TaskListPage({super.key});

  @override
  State<TaskListPage> createState() => _TaskListPageState();
}

class _TaskListPageState extends State<TaskListPage> {
  final _controller = TextEditingController();
  final GlobalKey<AnimatedListState> _listKey = GlobalKey<AnimatedListState>();
  List<Task> _tasks = [];
  int _nextTaskId = 0;
  final Map<int, Timer> _taskTimers = {};
  static const _prefsKey = 'tasks_v1';

  @override
  void initState() {
    super.initState();
    _loadTasks();
  }

  Future<void> _loadTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_prefsKey);
    if (jsonStr != null) {
      final List<dynamic> decoded = jsonDecode(jsonStr);
      setState(() {
        _tasks = decoded
            .map((e) => Task.fromJson(e as Map<String, dynamic>))
            .toList();
        if (_tasks.isNotEmpty) {
          _nextTaskId =
              _tasks.map((t) => t.id).reduce((a, b) => a > b ? a : b) + 1;
        }
      });
      // schedule in-app task reminders for due dates
      for (final task in _tasks) {
        if (task.dueDate != null) _scheduleInAppTaskReminder(task);
      }
    }
  }

  Future<void> _saveTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_tasks.map((t) => t.toJson()).toList());
    await prefs.setString(_prefsKey, encoded);
  }

  void _scheduleInAppTaskReminder(Task task) {
    if (task.dueDate == null) return;
    final now = DateTime.now();
    final diff = task.dueDate!.difference(now);
    if (diff.isNegative) return;
    _taskTimers[task.id]?.cancel();
    _taskTimers[task.id] = Timer(diff, () async {
      // show notification and dialog
      await _NotificationService().showNotification(
        task.id + 100000,
        'Task due: ${task.title}',
        'Task "${task.title}" is due now.',
      );
      if (mounted) {
        showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Task due'),
            content: Text('Task "${task.title}" is due.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    });
  }

  Future<void> _scheduleTaskNotification(Task task) async {
    if (task.dueDate == null) return;
    await _NotificationService().scheduleAlarm(
      task.id + 100000,
      'Task due: ${task.title}',
      'Task "${task.title}" is due now.',
      task.dueDate!,
    );
  }

  Future<void> _cancelTaskNotification(int id) async {
    _taskTimers[id]?.cancel();
    _taskTimers.remove(id);
    await _NotificationService().cancel(id + 100000);
  }

  void _addTask(String title) {
    if (title.trim().isEmpty) return;
    final newTask = Task(id: _nextTaskId++, title: title.trim());
    setState(() {
      _tasks.insert(0, newTask);
      _controller.clear();
    });
    _listKey.currentState?.insertItem(
      0,
      duration: const Duration(milliseconds: 300),
    );
    _saveTasks();
  }

  void _toggleTask(int index) {
    setState(() {
      _tasks[index].done = !_tasks[index].done;
    });
    _saveTasks();
  }

  void _removeTask(int index) {
    final removed = _tasks.removeAt(index);
    _cancelTaskNotification(removed.id);
    _listKey.currentState?.removeItem(
      index,
      (context, animation) => _buildTaskItem(removed, index, animation),
      duration: const Duration(milliseconds: 300),
    );
    _saveTasks();
  }

  Widget _buildTaskItem(Task task, int index, Animation<double> animation) {
    return SizeTransition(
      sizeFactor: animation,
      axisAlignment: 0.0,
      child: Dismissible(
        key: ValueKey(task.id),
        direction: DismissDirection.endToStart,
        background: Container(
          color: Colors.red,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: const Icon(Icons.delete, color: Colors.white),
        ),
        onDismissed: (_) => _removeTask(index),
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: ExpansionTile(
            leading: AnimatedScale(
              scale: task.done ? 0.9 : 1.0,
              duration: const Duration(milliseconds: 200),
              child: Checkbox(
                value: task.done,
                onChanged: (_) => _toggleTask(index),
              ),
            ),
            title: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(
                fontSize: 16,
                decoration: task.done
                    ? TextDecoration.lineThrough
                    : TextDecoration.none,
                color: task.done ? Colors.grey : null,
              ),
              child: Text(task.title),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (task.dueDate != null)
                  Text('Due: ${task.dueDate!.toLocal()}'),
                Text(
                  '${task.subtasks.where((s) => s.done).length}/${task.subtasks.length} subtasks',
                ),
              ],
            ),
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          ElevatedButton.icon(
                            icon: const Icon(Icons.calendar_today),
                            label: const Text('Set due'),
                            onPressed: () async {
                              final now = DateTime.now();
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: task.dueDate ?? now,
                                firstDate: now,
                                lastDate: DateTime(now.year + 5),
                              );
                              if (picked == null) return;
                              if (!mounted) return;
                              final time = await showTimePicker(
                                context: context,
                                initialTime: TimeOfDay.fromDateTime(
                                  task.dueDate ?? now,
                                ),
                              );
                              if (time == null) return;
                              if (!mounted) return;
                              final dt = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                                time.hour,
                                time.minute,
                              );
                              setState(() {
                                task.dueDate = dt;
                              });
                              await _saveTasks();
                              _scheduleInAppTaskReminder(task);
                              await _scheduleTaskNotification(task);
                            },
                          ),
                          const SizedBox(width: 8),
                          if (task.dueDate != null)
                            TextButton.icon(
                              icon: const Icon(Icons.clear),
                              label: const Text('Clear due'),
                              onPressed: () async {
                                setState(() {
                                  task.dueDate = null;
                                });
                                await _saveTasks();
                                await _cancelTaskNotification(task.id);
                              },
                            ),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(Icons.delete_forever),
                            onPressed: () => _removeTask(index),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Column(
                        children: [
                          ...task.subtasks.asMap().entries.map((entry) {
                            final si = entry.key;
                            final sub = entry.value;
                            return ListTile(
                              dense: true,
                              leading: Checkbox(
                                value: sub.done,
                                onChanged: (v) {
                                  setState(() {
                                    sub.done = v ?? false;
                                  });
                                  _saveTasks();
                                },
                              ),
                              title: Text(
                                sub.title,
                                style: TextStyle(
                                  decoration: sub.done
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete),
                                onPressed: () {
                                  setState(() {
                                    task.subtasks.removeAt(si);
                                  });
                                  _saveTasks();
                                },
                              ),
                            );
                          }).toList(),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  decoration: const InputDecoration(
                                    hintText: 'Add subtask',
                                  ),
                                  onSubmitted: (txt) async {
                                    if (txt.trim().isEmpty) return;
                                    setState(() {
                                      task.subtasks.insert(
                                        0,
                                        SubTask(title: txt.trim()),
                                      );
                                    });
                                    await _saveTasks();
                                  },
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add),
                                onPressed: () async {
                                  // focus handled by TextField submit
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAddTaskDialog() {
    final ctl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add task'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Task title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final t = ctl.text.trim();
              if (t.isNotEmpty) {
                _addTask(t);
                Navigator.of(context).pop();
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Task Manager')),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddTaskDialog,
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                const Text(
                  'My Tasks',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                IconButton(icon: const Icon(Icons.search), onPressed: () {}),
                IconButton(
                  icon: const Icon(Icons.filter_list),
                  onPressed: () {},
                ),
              ],
            ),
          ),
          Expanded(
            child: _tasks.isEmpty
                ? const Center(child: Text('No tasks yet — add one!'))
                : AnimatedList(
                    key: _listKey,
                    initialItemCount: _tasks.length,
                    itemBuilder: (context, index, animation) {
                      final task = _tasks[index];
                      return _buildTaskItem(task, index, animation);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class ClockPage extends StatefulWidget {
  const ClockPage({super.key});

  @override
  State<ClockPage> createState() => _ClockPageState();
}

class _ClockPageState extends State<ClockPage> {
  // Timer
  Duration _remaining = Duration.zero;
  Timer? _timer;
  bool _running = false;
  final _minutesController = TextEditingController();

  // Alarms
  List<AlarmItem> _alarms = [];
  static const _alarmsKey = 'alarms_v1';
  int _nextAlarmId = 0;

  // In-app alarm timers and audio
  final Map<int, Timer> _alarmTimers = {};
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    _loadAlarms();
  }

  Future<void> _loadAlarms() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_alarmsKey);
    if (jsonStr != null) {
      final List<dynamic> decoded = jsonDecode(jsonStr);
      setState(() {
        _alarms = decoded
            .map((e) => AlarmItem.fromJson(e as Map<String, dynamic>))
            .toList();
        if (_alarms.isNotEmpty) {
          _nextAlarmId =
              _alarms.map((a) => a.id).reduce((a, b) => a > b ? a : b) + 1;
        }
      });
      // schedule in-app timers for alarms when app is running
      for (final alarm in _alarms) {
        if (alarm.enabled) _scheduleInAppAlarm(alarm);
      }
    }
  }

  Future<void> _saveAlarms() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_alarms.map((a) => a.toJson()).toList());
    await prefs.setString(_alarmsKey, encoded);
  }

  void _startTimer(Duration duration) {
    _timer?.cancel();
    setState(() {
      _remaining = duration;
      _running = true;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_remaining.inSeconds <= 1) {
        _timer?.cancel();
        setState(() {
          _remaining = Duration.zero;
          _running = false;
        });
        _onTimerFinished();
      } else {
        setState(() {
          _remaining -= const Duration(seconds: 1);
        });
      }
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    setState(() {
      _remaining = Duration.zero;
      _running = false;
    });
  }

  void _pauseTimer() {
    _timer?.cancel();
    setState(() {
      _running = false;
    });
  }

  Future<void> _onTimerFinished() async {
    // show notification and play default sound
    await _NotificationService().showNotification(
      0,
      'Timer finished',
      'Your timer has completed.',
    );
    // Also play sound
    await _playAlarmSound();
    // Also show dialog if app in foreground
    if (mounted) {
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Timer finished'),
          content: const Text('Your timer has completed.'),
          actions: [
            TextButton(
              onPressed: () {
                _stopAlarmSound();
                Navigator.of(context).pop();
              },
              child: const Text('Stop & OK'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _playAlarmSound() async {
    try {
      // public sample alarm sound
      const url = 'https://actions.google.com/sounds/v1/alarms/bugle_tune.ogg';
      await _audioPlayer.setReleaseMode(ReleaseMode.loop);
      await _audioPlayer.play(UrlSource(url));
      setState(() {
        _isPlaying = true;
      });
    } catch (e) {
      // ignore
    }
  }

  Future<void> _stopAlarmSound() async {
    await _audioPlayer.stop();
    setState(() {
      _isPlaying = false;
    });
  }

  void _scheduleInAppAlarm(AlarmItem alarm) {
    final now = DateTime.now();
    final diff = alarm.time.difference(now);
    if (diff.isNegative) return;
    _alarmTimers[alarm.id]?.cancel();
    _alarmTimers[alarm.id] = Timer(diff, () async {
      // when in-app, show notification, dialog and play sound
      await _NotificationService().showNotification(
        alarm.id,
        'Alarm',
        'Alarm for ${alarm.time.toLocal()}',
      );
      await _playAlarmSound();
      if (mounted) {
        showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Alarm'),
            content: Text('Alarm for ${alarm.time.toLocal()}'),
            actions: [
              TextButton(
                onPressed: () {
                  _stopAlarmSound();
                  Navigator.of(context).pop();
                },
                child: const Text('Stop'),
              ),
            ],
          ),
        );
      }
    });
  }

  Future<void> _addAlarm(DateTime dt) async {
    final id = _nextAlarmId++;
    final alarm = AlarmItem(id: id, time: dt);
    setState(() {
      _alarms.add(alarm);
    });
    await _saveAlarms();
    await _NotificationService().scheduleAlarm(
      id,
      'Alarm',
      'Alarm for ${dt.toLocal()}',
      dt,
    );
    _scheduleInAppAlarm(alarm);
  }

  Future<void> _removeAlarm(int id) async {
    setState(() {
      _alarms.removeWhere((a) => a.id == id);
    });
    await _saveAlarms();
    await _NotificationService().cancel(id);
    _alarmTimers[id]?.cancel();
    _alarmTimers.remove(id);
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inHours.toString().padLeft(2, '0')}:$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Clock')),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Timer',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _minutesController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: 'Duration in minutes',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _running
                        ? null
                        : () {
                            final minutes =
                                int.tryParse(_minutesController.text) ?? 0;
                            if (minutes > 0) {
                              _startTimer(Duration(minutes: minutes));
                            }
                          },
                    child: const Text('Start'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('Remaining: ${_formatDuration(_remaining)}'),
                  const SizedBox(width: 16),
                  IconButton(
                    icon: const Icon(Icons.pause),
                    onPressed: _running ? _pauseTimer : null,
                  ),
                  IconButton(
                    icon: const Icon(Icons.stop),
                    onPressed: _remaining > Duration.zero ? _stopTimer : null,
                  ),
                ],
              ),
              const Divider(height: 24),
              const Text(
                'Alarms',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: now,
                    firstDate: now,
                    lastDate: DateTime(now.year + 2),
                  );
                  if (picked == null) return;
                  if (!mounted) return;
                  final time = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.now(),
                  );
                  if (time == null) return;
                  if (!mounted) return;
                  final dt = DateTime(
                    picked.year,
                    picked.month,
                    picked.day,
                    time.hour,
                    time.minute,
                  );
                  await _addAlarm(dt);
                },
                child: const Text('Add Alarm'),
              ),
              const SizedBox(height: 8),
              if (_isPlaying)
                Row(
                  children: [
                    const Text('Alarm playing...'),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: _stopAlarmSound,
                      child: const Text('Stop Sound'),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              ..._alarms.map((a) {
                return ListTile(
                  title: Text('Alarm at ${a.time.toLocal()}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_forever),
                    onPressed: () => _removeAlarm(a.id),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
}

class _NotificationService {
  static final _NotificationService _singleton =
      _NotificationService._internal();
  factory _NotificationService() => _singleton;

  late FlutterLocalNotificationsPlugin _plugin;

  _NotificationService._internal();

  Future<void> init() async {
    _plugin = FlutterLocalNotificationsPlugin();

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    const settings = InitializationSettings(android: android, iOS: ios);

    tzdata.initializeTimeZones();
    // Avoid using flutter_native_timezone (avoids plugin build issues on some platforms).
    // Use UTC as the scheduling base; alarms are scheduled using UTC timestamps.
    tz.setLocalLocation(tz.getLocation('UTC'));

    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        // handle notification tap if needed
      },
    );
  }

  Future<void> showNotification(int id, String title, String body) async {
    const androidDetails = AndroidNotificationDetails(
      'default_channel',
      'Default',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
    );
    const iosDetails = DarwinNotificationDetails();
    const platform = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );
    await _plugin.show(id, title, body, platform);
  }

  Future<void> scheduleAlarm(
    int id,
    String title,
    String body,
    DateTime dt,
  ) async {
    // Convert to UTC and schedule using UTC tz location so we don't depend on the
    // flutter_native_timezone plugin which can cause build issues on some platforms.
    final scheduled = tz.TZDateTime.from(dt.toUtc(), tz.getLocation('UTC'));
    const androidDetails = AndroidNotificationDetails(
      'alarm_channel',
      'Alarms',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
    );
    const iosDetails = DarwinNotificationDetails();
    const platform = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );
    // Call zonedSchedule with required parameters for the installed plugin version.
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      scheduled,
      platform,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  Future<void> cancel(int id) async {
    await _plugin.cancel(id);
  }
}
