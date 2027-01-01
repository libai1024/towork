import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towork/app/local_workspace_session.dart';
import 'package:towork/data/local/app_database.dart';
import 'package:towork/data/local/workspace_command_store.dart';
import 'package:towork/data/local/workspace_database_lock.dart';
import 'package:towork/domain/workspace/workspace_commands.dart';
import '../../test/support/free/history_seed.dart';

import '../../test/support/free/workspace_trace.dart';
const repeats=int.fromEnvironment('SAMPLES',defaultValue:10);

void main(){
  test('D1 historical read, commit and cross-engine workload',()async{
    final dir=await Directory.systemTemp.createTemp('towork_history_');
    final previous=driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases=true;
    addTearDown(()async{driftRuntimeOptions.dontWarnAboutMultipleDatabases=previous;await dir.delete(recursive:true);});
    for(final history in [0,10000]){
      final file=File('${dir.path}/bench_$history.db');
      final seeded=AppDatabase.background(file);
      await seedHistory(seeded,history);
      await seeded.close();
      final trace=WorkspaceTrace();
      final peer=AppDatabase.background(file);
      final external=SqliteWorkspaceCommandStore(peer,clock:()=>historyNow);
      final metrics=<String,List<Map<String,int>>>{};
      for(int i=0;i<repeats;i++){
        late AppDatabase db;
        late SqliteWorkspaceCommandStore store;
        late LocalWorkspaceSession session;
        int projections=0;
        Future<void> measure(String path,Future<void> Function() work)async{
          trace.reset();projections=0;
          final timer=Stopwatch()..start();
          await work();timer.stop();
          metrics.putIfAbsent(path,()=>[]).add({'us':timer.elapsedMicroseconds,'sql':trace.sql,'rows':trace.decoded,'projections':projections});
        }
        await measure('open',()async{
          db=AppDatabase(NativeDatabase.createInBackground(file,setup:configureWorkspaceConnection).interceptWith(trace));
          store=SqliteWorkspaceCommandStore(db,clock:()=>historyNow);
          final snapshot=const bool.fromEnvironment('FULL_SCAN')?await store.load():await store.loadActive();
          session=LocalWorkspaceSession(store,snapshot,activeOnly:!const bool.fromEnvironment('FULL_SCAN'));
          session.todos.addListener((_)=>projections++);
        });
        for(final change in ['row','done','peer']){
          if(change=='peer') await external.execute(editHistoryFixture(change,i));
          await measure(change,()async{
            if(change=='peer'){
               db.markTablesUpdated(db.allTables);
               await session.refresh();
            }else{
               await session.execute(editHistoryFixture(change,i));
            }
          });
        }
        expect(session.snapshot.find(WorkspaceEntityKind.todo,'live_31')!.data['title'],'跨窗 $i');
        await session.dispose();
        await db.close();
      }
      await peer.close();
      for(final entry in metrics.entries){
        final samples=entry.value;
        final summary=<String,Object>{'history':history,'path':entry.key,'n':samples.length};
        for(final k in samples.first.keys){
          final values=samples.map((s)=>s[k]!).toList()..sort();
          for(final p in [50,95]){summary['${k}_p$p']=values[(values.length*p/100).ceil()-1];}
        }
        // ignore: avoid_print
        print('HISTORY ${jsonEncode(summary)}');
      }
    }
  },timeout:const Timeout(Duration(minutes:4)));
}
