/* hbframe demo: a year of invoices -> totals, pivot, top customers, a chart
   build: hbmk2 demo.prg ../../hbplot/hbplot.hbc   (hbplot next to hbframe) */

PROCEDURE Main()

   LOCAL o, oK, aKupci := { "Đurđević d.o.o.", "Čačak promet", "Žarko i sinovi", "Ćirić komerc", "Mlekara Subotica", "Pekara Kruh" }
   LOCAL i, g, a, oChart

   HF_Collation( "SR" )                         /* sort texts by the Serbian alphabet */

   /* 2000 invoices */
   hb_RandomSeed( 11 )
   o := HFrame():New( { "broj", "datum", "kupac_id", "iznos" } )
   FOR i := 1 TO 2000
      o:AddRow( { i, 0d20260101 + hb_RandomInt( 0, 364 ), hb_RandomInt( 1, 6 ), Round( hb_Random( 500, 50000 ), 2 ) } )
   NEXT
   oK := HFrame():New( { "kupac_id", "kupac", "grad" }, ;
      { { 1, aKupci[ 1 ], "Beograd" }, { 2, aKupci[ 2 ], "Čačak" }, { 3, aKupci[ 3 ], "Niš" }, ;
        { 4, aKupci[ 4 ], "Beograd" }, { 5, aKupci[ 5 ], "Subotica" }, { 6, aKupci[ 6 ], "Novi Sad" } } )
   o:Serbian()

   ? "Prvih 5 računa:"
   ? o:Head( 5 ):ToString()

   o := o:Join( oK, "kupac_id" )
   o:AddCol( "kvartal", {| r | "Q" + hb_ntos( Int( ( Month( r[ "datum" ] ) - 1 ) / 3 ) + 1 ) } )
   o:AddCol( "mesec", {| r | Month( r[ "datum" ] ) } )

   ? "Promet po kupcu:"
   g := o:GroupBy( "kupac", { { "iznos", "sum", "promet" }, { "iznos", "count", "računa" }, { "iznos", "mean", "prosek" } } )
   ? g:Sort( "promet", .T. ):ToString()

   ? "Kupci x kvartali:"
   ? o:Pivot( "kupac", "kvartal", "iznos", "sum", 0 ):ToString()

   ? "Po gradu:"
   ? o:ValueCounts( "grad" ):ToString()

   ? "Statistika iznosa:"
   ? o:Describe( "iznos" ):ToString()

   /* chart of the monthly turnover, with a 3 month moving average */
   g := o:GroupBy( "mesec", { "iznos", "sum", "promet" } )
   g:AddCol( "prosek 3 m.", g:Rolling( "promet", 3 ) )
   a := g:ToSeries( "mesec", { "promet", "prosek 3 m." } )
   a[ 1 ] := { "jan", "feb", "mar", "apr", "maj", "jun", "jul", "avg", "sep", "okt", "nov", "dec" }
   AAdd( a[ 2 ][ 2 ], NIL )                     /* color: default */
   AAdd( a[ 2 ][ 2 ], "line" )                  /* the average as a line over the bars */
   oChart := HPChart():New( "Promet po mesecima 2026", "bar", a[ 1 ], a[ 2 ] )
   oChart:Serbian()
   oChart:SavePNG( "promet.png" )
   ? "promet.png"

   RETURN
