/* hbframe unit tests */

STATIC s_nPass := 0, s_nFail := 0

PROCEDURE Main()

   LOCAL o, g, p, j, c, a, d, aR

   o := HFrame():New( { "kupac", "datum", "iznos", "grad" }, { ;
      { "Petar", 0d20260105, 100, "BG" }, ;
      { "Ana", 0d20260110, 250.5, "NS" }, ;
      { "Petar", 0d20260203, 300, "BG" }, ;
      { "Marko", 0d20260215, NIL, "NI" }, ;
      { "Ana", 0d20260220, 49.5, "NS" }, ;
      { "Petar", 0d20260301, 50, NIL } } )

   Check( "rows", o:Rows(), 6 )
   Check( "cols", o:Cols(), 4 )
   Check( "get", o:Get( 2, "IZNOS" ), 250.5 )
   Check( "sum", o:Sum( "iznos" ), 750 )
   Check( "count", o:Count( "iznos" ), 5 )
   Check( "mean", o:Mean( "iznos" ), 150 )
   Check( "min", o:Min( "iznos" ), 49.5 )
   Check( "max date", o:Max( "datum" ), 0d20260301 )
   Check( "unique", o:Unique( "kupac" ), { "Ana", "Marko", "Petar" } )

   /* group by */
   g := o:GroupBy( "kupac", { { "iznos", "sum" }, { "iznos", "count", "N" }, { "*", "size" } } )
   Check( "group names", g:Names(), { "kupac", "iznos_SUM", "N", "size" } )
   Check( "group keys", g:Col( "kupac" ), { "Ana", "Marko", "Petar" } )
   Check( "group sum", g:Col( "iznos_SUM" ), { 300, 0, 450 } )
   Check( "group count", g:Col( "N" ), { 2, 0, 3 } )
   Check( "group size", g:Col( "size" ), { 2, 1, 3 } )
   o:AddCol( "mesec", {| r | Month( r[ "datum" ] ) } )
   g := o:GroupBy( { "kupac", "mesec" }, { "iznos", "sum" } )
   Check( "group 2 keys", g:Col( "kupac" ), { "Ana", "Ana", "Marko", "Petar", "Petar", "Petar" } )
   Check( "group 2 order", g:Col( "mesec" ), { 1, 2, 2, 1, 2, 3 } )

   /* where, sort */
   Check( "where", o:Where( {| r | HB_ISNUMERIC( r[ "IZNOS" ] ) .AND. r[ "iznos" ] >= 100 } ):Col( "iznos" ), { 100, 250.5, 300 } )
   Check( "sort desc", o:Sort( "iznos", .T. ):Col( "iznos" ), { 300, 250.5, 100, 50, 49.5, NIL } )
   Check( "sort 2", o:Sort( { "kupac", "iznos" }, { .F., .T. } ):Col( "iznos" ), { 250.5, 49.5, NIL, 300, 100, 50 } )
   Check( "sort stable", o:Sort( "grad" ):Col( "kupac" ), { "Petar", "Petar", "Marko", "Ana", "Ana", "Petar" } )

   /* pivot */
   p := o:Pivot( "kupac", "mesec", "iznos", "sum", 0 )
   Check( "pivot names", p:Names(), { "kupac", "1", "2", "3" } )
   Check( "pivot Ana", { p:Get( 1, "1" ), p:Get( 1, "2" ), p:Get( 1, "3" ) }, { 250.5, 49.5, 0 } )
   Check( "pivot Petar", { p:Get( 3, "1" ), p:Get( 3, "2" ), p:Get( 3, "3" ) }, { 100, 300, 50 } )

   /* join */
   c := HFrame():New( { "kupac", "pib" }, { { "Ana", "111" }, { "Petar", "222" }, { "Jovan", "333" } } )
   j := o:Join( c, "kupac" )
   Check( "inner rows", j:Rows(), 5 )
   Check( "inner pib", j:Col( "pib" ), { "222", "111", "222", "111", "222" } )
   Check( "left rows", o:Join( c, "kupac", "left" ):Rows(), 6 )
   Check( "left nil", o:Join( c, "kupac", "left" ):Get( 4, "pib" ), NIL )
   j := o:Join( c, "kupac", "outer" )
   Check( "outer rows", j:Rows(), 7 )
   Check( "outer key", j:Get( 7, "kupac" ), "Jovan" )
   Check( "right rows", o:Join( c, "kupac", "right" ):Rows(), 6 )
   Check( "join suffix", o:Join( HFrame():New( { "kupac", "grad" }, { { "Ana", "X" } } ), "kupac" ):Names()[ 6 ], "grad_R" )

   /* describe: 1..10 as pandas */
   a := {}
   AEval( Array( 10 ), {| x, i | HB_SYMBOL_UNUSED( x ), AAdd( a, i ) } )
   d := HF_FromColumns( { "x" => a } ):Describe()
   Check( "describe", Round( d:Get( 3, "x" ), 10 ), Round( 3.0276503540974917, 10 ) )
   Check( "quartiles", { d:Get( 5, "x" ), d:Get( 6, "x" ), d:Get( 7, "x" ) }, { 3.25, 5.5, 7.75 } )

   /* value counts, cumulative, rolling */
   Check( "valuecounts", o:ValueCounts( "kupac" ):ToArray(), { { "Petar", 3 }, { "Ana", 2 }, { "Marko", 1 } } )
   d := HF_FromColumns( { "v" => { 10, 20, 30, 40, 50 } } )
   Check( "cumsum", d:CumSum( "v" ), { 10, 30, 60, 100, 150 } )
   Check( "diff", d:Diff( "v" ), { NIL, 10, 10, 10, 10 } )
   Check( "pct", d:PctChange( "v" )[ 2 ], 100 )
   Check( "rolling", d:Rolling( "v", 3 ), { NIL, NIL, 20, 30, 40 } )

   /* missing values */
   Check( "dropna", o:DropNA():Rows(), 4 )
   Check( "dropna col", o:DropNA( "iznos" ):Rows(), 5 )
   Check( "fillna", o:Clone():FillNA( "iznos", 0 ):Sum( "iznos" ), 750 )

   /* hashes, concat, select, drop */
   d := HF_FromHashes( { { "a" => 1, "b" => "x" }, { "a" => 2, "c" => .T. } } )
   Check( "hashes", { d:Names(), d:Get( 2, "b" ), d:Get( 2, "c" ) }, { { "a", "b", "c" }, NIL, .T. } )
   d := HF_Concat( { o:Select( { "kupac", "iznos" } ), c } )
   Check( "concat", { d:Rows(), d:Names(), d:Get( 9, "pib" ), d:Get( 9, "iznos" ) }, { 9, { "kupac", "iznos", "pib" }, "333", NIL } )
   Check( "drop", o:Clone():Drop( { "datum", "grad" } ):Names(), { "kupac", "iznos", "mesec" } )
   Check( "head", o:Head( 2 ):Col( "kupac" ), { "Petar", "Ana" } )
   Check( "tail", o:Tail( 2 ):Col( "kupac" ), { "Ana", "Petar" } )

   /* CSV */
   c := 'naziv;cena;datum;napomena' + Chr( 10 ) + ;
        '"Mleko; 1l";1.234,50;30.11.2026;"rekao je ""da"""' + Chr( 10 ) + ;
        'Hleb;45;2026-12-01;' + Chr( 10 ) + ;
        '"Više' + Chr( 10 ) + 'redova";-2,5;;x' + Chr( 10 )
   d := HF_FromCSV( c, NIL, .T., ",", .T. )
   Check( "csv rows", d:Rows(), 3 )
   Check( "csv quote", d:Get( 1, "naziv" ), "Mleko; 1l" )
   Check( "csv num", d:Col( "cena" ), { 1234.5, 45, -2.5 } )
   Check( "csv date", d:Col( "datum" ), { 0d20261130, 0d20261201, NIL } )
   Check( "csv quotes", d:Get( 1, "napomena" ), 'rekao je "da"' )
   Check( "csv newline", d:Get( 3, "naziv" ), "Više" + Chr( 10 ) + "redova" )
   Check( "csv empty", d:Get( 2, "napomena" ), NIL )
   d:Serbian()
   p := HF_FromCSV( d:ToCSV(), NIL, .T., ",", .T. )
   Check( "csv round trip", p:ToArray(), d:ToArray() )
   Check( "csv exp", HF_FromCSV( "x" + Chr( 10 ) + "1.5e3" + Chr( 10 ) + "-2E-2", NIL, .T., ".", .T. ):Col( "x" ), { 1500, -0.02 } )

   /* DBF */
   o:SaveDBF( "test_hf.dbf" )
   d := HF_FromDBF( "test_hf.dbf" )
   Check( "dbf rows", d:Rows(), 6 )
   Check( "dbf names", d:Names(), { "KUPAC", "DATUM", "IZNOS", "GRAD", "MESEC" } )
   Check( "dbf sum", d:Sum( "IZNOS" ), 750 )
   Check( "dbf date", d:Get( 6, "DATUM" ), 0d20260301 )
   Check( "dbf for", HF_FromDBF( "test_hf.dbf", { "KUPAC", "IZNOS" }, {|| FIELD->IZNOS > 100 } ):Col( "KUPAC" ), { "Ana", "Petar" } )
   FErase( "test_hf.dbf" )

   /* chart data for hbplot */
   aR := o:GroupBy( "kupac", { "iznos", "sum" } ):ToSeries( "kupac" )
   Check( "series", aR, { { "Ana", "Marko", "Petar" }, { { "iznos_SUM", { 300, 0, 450 } } } } )

   /* Serbian alphabet */
   d := HFrame():New( { "ime" }, { { "Žarko" }, { "Zoran" }, { "Ćirić" }, { "Čačak" }, { "Cvetko" }, { "Đorđe" }, ;
                                  { "Dragan" }, { "Džinić" }, { "šećer" }, { "Sava" }, { "ana" }, { "Бојан" }, { "Lazar" }, { "Ljubiša" } } )
   Check( "bytes", d:Sort( "ime" ):Col( "ime" )[ 1 ], "Cvetko" )
   HF_Collation( "SR" )
   Check( "serbian", d:Sort( "ime" ):Col( "ime" ), { "ana", "Бојан", "Cvetko", "Čačak", "Ćirić", "Dragan", "Džinić", "Đorđe", ;
                                                     "Lazar", "Ljubiša", "Sava", "šećer", "Zoran", "Žarko" } )
   Check( "serbian unique", d:Unique( "ime" )[ 4 ], "Čačak" )
   HF_Collation( NIL )

   ? o:ToString()
   ? o:Clone():Serbian():Describe():ToString()

   ? "passed:", hb_ntos( s_nPass ), " failed:", hb_ntos( s_nFail )
   ErrorLevel( iif( s_nFail == 0, 0, 1 ) )

   RETURN

STATIC PROCEDURE Check( cName, xGot, xExp )

   IF Same( xGot, xExp )
      s_nPass++
   ELSE
      s_nFail++
      ? "FAIL", cName, "got:", hb_ValToExp( xGot ), "expected:", hb_ValToExp( xExp )
   ENDIF

   RETURN

/* equal values; numbers with a tolerance, arrays element by element */
STATIC FUNCTION Same( a, b )

   LOCAL i

   IF HB_ISNUMERIC( a ) .AND. HB_ISNUMERIC( b )
      RETURN Abs( a - b ) <= 0.000000001 * Max( 1, Abs( b ) )
   ENDIF
   IF HB_ISARRAY( a ) .AND. HB_ISARRAY( b )
      IF Len( a ) != Len( b )
         RETURN .F.
      ENDIF
      FOR i := 1 TO Len( a )
         IF ! Same( a[ i ], b[ i ] )
            RETURN .F.
         ENDIF
      NEXT
      RETURN .T.
   ENDIF

   RETURN ValType( a ) == ValType( b ) .AND. a == b
