import 'dart:io';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toloka_client/search/models.dart';
import 'package:toloka_client/search/title_group.dart';
import 'package:toloka_client/sources/jackett_source.dart';
import 'package:toloka_client/sources/mybit_source.dart';
import 'package:toloka_client/sources/uakino_source.dart';
import 'package:toloka_client/ui/title/title_page.dart';
import 'package:toloka_client/sources/release_source.dart';
import 'pump_app.dart';

void main() {
  testWidgets('preview', (tester) async {
    await tester.runAsync(() async {
      final font = FontLoader('Manrope')..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
      await font.load();
      final icons = FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    });
    final d = Dio();
    final j = Jackett(Uri.https('example.org','/'),'');
    final sources = <TorrentSource>[UaKinoSource(d), MyBitSource(d), JackettSource(d,j,'1337x','1337x'), JackettSource(d,j,'yts','YTS'), JackettSource(d,j,'torrentleech','TorrentLeech')];
    final releases = [
      for (var i=0;i<5;i++)
        Release(id:'$i', source:sources[i].id, title:'Сінтел / Sintel (2010)', year:2010,
          sourceUrl:Uri.https('example.org','/'),
          quality:[Quality.fullHd1080, Quality.hd720, Quality.uhd4k, Quality.fullHd1080, Quality.fullHd1080][i],
          ukrainian:i==0? Ukrainian.dub : i==1?Ukrainian.audio:null,
          seeders:[18,null,32,74,8][i],sizeBytes:[850000000,null,2400000000,330000000,920000000][i]),
    ];
    await pumpApp(tester, size:const Size(460,900),sources:sources);
    final group=groupReleases(releases).first;
    final nav=tester.state<NavigatorState>(find.byType(Navigator).first);
    final key=GlobalKey();
    nav.push(MaterialPageRoute<void>(builder:(_)=>RepaintBoundary(key:key,child:TitlePage(group:group,heroTag:'sample',complete:true))));
    await tester.pumpAndSettle();
    Future<void> capture(String name) async {
      final box=key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image=await box.toImage(pixelRatio:2);
        final data=(await image.toByteData(format:ui.ImageByteFormat.png))!;
        await File('$name.png').writeAsBytes(data.buffer.asUint8List());
        image.dispose();
      });
    }
    await capture('details');
    final scroll=Scrollable.of(tester.element(find.text('Усі роздачі: 5')));
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await capture('sources');
  });
}
