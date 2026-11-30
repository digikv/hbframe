/*
 * hbframe - tables in memory for Harbour (like pandas DataFrame)
 *
 *    o := HF_FromDBF( "racuni.dbf" )
 *    ? o:Where( {| r | r[ "IZNOS" ] > 1000 } ) ;
 *       :GroupBy( "KUPAC", { { "IZNOS", "sum" }, { "IZNOS", "count" } } ) ;
 *       :Sort( "IZNOS_SUM", .T. ):Head( 10 ):ToString()
 *
 * A table has named columns; each column is a Harbour array of values (numbers,
 * strings, dates, logicals, NIL = missing value). Every method returns a new table,
 * except Set(), AddRow(), AddCol(), Drop(), Rename() and FillNA(), which change it.
 *
 * Copyright 2026 Srdjan Dragojlovic
 * License: GPL 2 or later with the Harbour exception (see LICENSE.txt)
 */

#include "hbclass.ch"
#include "error.ch"

STATIC s_hColl                  /* sort order of texts, NIL = bytes */

CREATE CLASS HFrame

   VAR aNames      INIT {}
   VAR aCols       INIT {}
   VAR cDecPoint   INIT "."
   VAR cThousand   INIT ""

   METHOD New( aNames, aRows )
   METHOD Rows()                  INLINE iif( Empty( ::aCols ), 0, Len( ::aCols[ 1 ] ) )
   METHOD Cols()                  INLINE Len( ::aNames )
   METHOD Names()                 INLINE AClone( ::aNames )
   METHOD ColPos( xCol, lError )
   METHOD Col( xCol )
   METHOD Get( nRow, xCol )
   METHOD Set( nRow, xCol, xValue )
   METHOD Row( nRow )
   METHOD AddRow( xRow )
   METHOD AddCol( cName, xValues )
   METHOD Drop( xCols )
   METHOD Rename( xCol, cNew )
   METHOD Select( xCols )
   METHOD Head( n )               INLINE ::Slice( 1, hb_defaultValue( n, 5 ) )
   METHOD Tail( n )               INLINE ::Slice( Max( 1, ::Rows() - hb_defaultValue( n, 5 ) + 1 ), ::Rows() )
   METHOD Slice( nFrom, nTo )
   METHOD Take( aIdx )
   METHOD Where( bCond )
   METHOD Sort( xCols, xDesc )
   METHOD GroupBy( xKeys, aAgg )
   METHOD Pivot( cRow, cCol, cValue, cAgg, xFill )
   METHOD Join( oRight, xOn, cHow, xRightOn )
   METHOD Describe( xCols )
   METHOD ValueCounts( xCol )
   METHOD Unique( xCol )
   METHOD Agg( xCol, cAgg )
   METHOD Sum( xCol )             INLINE ::Agg( xCol, "sum" )
   METHOD Mean( xCol )            INLINE ::Agg( xCol, "mean" )
   METHOD Min( xCol )             INLINE ::Agg( xCol, "min" )
   METHOD Max( xCol )             INLINE ::Agg( xCol, "max" )
   METHOD Count( xCol )           INLINE ::Agg( xCol, "count" )
   METHOD Median( xCol )          INLINE ::Agg( xCol, "median" )
   METHOD Std( xCol )             INLINE ::Agg( xCol, "std" )
   METHOD CumSum( xCol )
   METHOD Diff( xCol, nLag )
   METHOD PctChange( xCol, nLag )
   METHOD Rolling( xCol, nWindow, cAgg )
   METHOD DropNA( xCols )
   METHOD FillNA( xCols, xValue )
   METHOD Eval( bBlock )
   METHOD ToArray( lHeader )
   METHOD ToHashes()
   METHOD ToSeries( xCat, xValues )
   METHOD ToString( nMaxRows )
   METHOD ToCSV( cDelim )
   METHOD SaveCSV( cFile, cDelim ) INLINE hb_MemoWrit( cFile, ::ToCSV( cDelim ) )
   METHOD ToHTML()
   METHOD SaveDBF( cFile )
   METHOD Serbian()
   METHOD Clone()
   METHOD Empty_()                PROTECTED

ENDCLASS

/* HFrame():New( { "a", "b" }, { { 1, "x" }, { 2, "y" } } ) */
METHOD New( aNames, aRows ) CLASS HFrame

   LOCAL x, i

   ::aNames := {}
   ::aCols := {}
   IF HB_ISARRAY( aNames )
      FOR EACH x IN aNames
         AAdd( ::aNames, _HF_Str( x ) )
         AAdd( ::aCols, {} )
      NEXT
   ENDIF
   IF HB_ISARRAY( aRows )
      FOR EACH x IN ::aCols
         i := x:__enumIndex()
         ASize( x, Len( aRows ) )
         AEval( aRows, {| r, n | x[ n ] := iif( HB_ISARRAY( r ) .AND. Len( r ) >= i, r[ i ], NIL ) } )
      NEXT
   ENDIF

   RETURN Self

METHOD Empty_() CLASS HFrame

   LOCAL o := HFrame():New()

   o:cDecPoint := ::cDecPoint
   o:cThousand := ::cThousand

   RETURN o

METHOD Clone() CLASS HFrame

   LOCAL o := ::Empty_()

   o:aNames := AClone( ::aNames )
   o:aCols := AClone( ::aCols )        /* AClone() copies nested arrays too */

   RETURN o

METHOD Serbian() CLASS HFrame

   ::cDecPoint := ","
   ::cThousand := "."

   RETURN Self

/* column number of a name (any case) or a number; RTE when missing */
METHOD ColPos( xCol, lError ) CLASS HFrame

   LOCAL n := 0, c

   IF HB_ISNUMERIC( xCol )
      n := iif( xCol >= 1 .AND. xCol <= Len( ::aNames ), Int( xCol ), 0 )
   ELSEIF HB_ISSTRING( xCol )
      c := Upper( AllTrim( xCol ) )
      n := AScan( ::aNames, {| x | Upper( x ) == c } )
   ENDIF
   IF n == 0 .AND. hb_defaultValue( lError, .T. )
      _HF_Error( "column not found: " + _HF_Str( xCol ) )
   ENDIF

   RETURN n

METHOD Col( xCol ) CLASS HFrame
   RETURN AClone( ::aCols[ ::ColPos( xCol ) ] )

METHOD Get( nRow, xCol ) CLASS HFrame
   RETURN ::aCols[ ::ColPos( xCol ) ][ nRow ]

METHOD Set( nRow, xCol, xValue ) CLASS HFrame

   ::aCols[ ::ColPos( xCol ) ][ nRow ] := xValue

   RETURN Self

/* one row as a hash { name => value } */
METHOD Row( nRow ) CLASS HFrame

   LOCAL h := { => }, x

   hb_HCaseMatch( h, .F. )
   hb_HKeepOrder( h, .T. )
   FOR EACH x IN ::aNames
      h[ x ] := ::aCols[ x:__enumIndex() ][ nRow ]
   NEXT

   RETURN h

/* a row as an array (in column order) or a hash */
METHOD AddRow( xRow ) CLASS HFrame

   LOCAL x, i

   FOR EACH x IN ::aCols
      i := x:__enumIndex()
      IF HB_ISHASH( xRow )
         AAdd( x, iif( hb_HHasKey( xRow, ::aNames[ i ] ), xRow[ ::aNames[ i ] ], _HF_HGetCI( xRow, ::aNames[ i ] ) ) )
      ELSE
         AAdd( x, iif( HB_ISARRAY( xRow ) .AND. Len( xRow ) >= i, xRow[ i ], NIL ) )
      ENDIF
   NEXT

   RETURN Self

/* new (or replaced) column: an array of values, one value for all rows, or
   a block evaluated for every row: {| r | r[ "PRICE" ] * r[ "QTY" ] } */
METHOD AddCol( cName, xValues ) CLASS HFrame

   LOCAL n := ::ColPos( cName, .F. ), a, i, nRows := ::Rows()

   IF HB_ISEVALITEM( xValues )
      a := Array( nRows )
      FOR i := 1 TO nRows
         a[ i ] := Eval( xValues, ::Row( i ), i )
      NEXT
   ELSEIF HB_ISARRAY( xValues )
      a := AClone( xValues )
      IF ! Empty( ::aCols )
         ASize( a, nRows )
      ENDIF
   ELSE
      a := Array( nRows )
      AFill( a, xValues )
   ENDIF
   IF n == 0
      AAdd( ::aNames, cName )
      AAdd( ::aCols, a )
   ELSE
      ::aCols[ n ] := a
   ENDIF

   RETURN Self

METHOD Drop( xCols ) CLASS HFrame

   LOCAL x, n

   FOR EACH x IN _HF_List( xCols )
      IF ( n := ::ColPos( x ) ) > 0
         hb_ADel( ::aNames, n, .T. )
         hb_ADel( ::aCols, n, .T. )
      ENDIF
   NEXT

   RETURN Self

METHOD Rename( xCol, cNew ) CLASS HFrame

   ::aNames[ ::ColPos( xCol ) ] := cNew

   RETURN Self

METHOD Select( xCols ) CLASS HFrame

   LOCAL o := ::Empty_(), x, n

   FOR EACH x IN _HF_List( xCols )
      n := ::ColPos( x )
      AAdd( o:aNames, ::aNames[ n ] )
      AAdd( o:aCols, AClone( ::aCols[ n ] ) )
   NEXT

   RETURN o

METHOD Slice( nFrom, nTo ) CLASS HFrame

   LOCAL aIdx := {}, i

   nFrom := Max( 1, hb_defaultValue( nFrom, 1 ) )
   nTo := Min( ::Rows(), hb_defaultValue( nTo, ::Rows() ) )
   FOR i := nFrom TO nTo
      AAdd( aIdx, i )
   NEXT

   RETURN ::Take( aIdx )

/* the rows of the positions aIdx, in that order */
METHOD Take( aIdx ) CLASS HFrame

   LOCAL o := ::Empty_(), c, a, i

   o:aNames := AClone( ::aNames )
   FOR EACH c IN ::aCols
      a := Array( Len( aIdx ) )
      FOR i := 1 TO Len( aIdx )
         a[ i ] := c[ aIdx[ i ] ]
      NEXT
      AAdd( o:aCols, a )
   NEXT

   RETURN o

/* rows for which bCond( hRow, nRow ) is .T. */
METHOD Where( bCond ) CLASS HFrame

   LOCAL aIdx := {}, i

   FOR i := 1 TO ::Rows()
      IF Eval( bCond, ::Row( i ), i )
         AAdd( aIdx, i )
      ENDIF
   NEXT

   RETURN ::Take( aIdx )

/* stable sort by one or more columns; xDesc: .T. or an array of .T./.F. per column;
   missing values (NIL) go to the end */
METHOD Sort( xCols, xDesc ) CLASS HFrame

   LOCAL aKeys := _HF_List( xCols ), nRows := ::Rows(), pIdx, k, lDesc

   IF nRows < 2
      RETURN ::Clone()
   ENDIF
   /* as numpy.lexsort: a stable sort (nd_ArgSort() of hbnumpy) by every key,
      from the last key to the first one */
   pIdx := nd_Range( 1, nRows )
   FOR k := Len( aKeys ) TO 1 STEP -1
      lDesc := iif( HB_ISARRAY( xDesc ), hb_defaultValue( _AGet( xDesc, k ), .F. ), hb_defaultValue( xDesc, .F. ) )
      pIdx := nd_Take( pIdx, nd_ArgSort( nd_Take( nd_FromArray( _HF_SortCodes( ::aCols[ ::ColPos( aKeys[ k ] ) ], lDesc ) ), pIdx ) ) )
   NEXT

   RETURN ::Take( nd_ToArray( pIdx ) )

/* GroupBy( "CUSTOMER", { { "AMOUNT", "sum" }, { "AMOUNT", "count", "N" } } )
   aggregates: sum mean min max count (values, not NIL) size (rows) first last
   median std var nunique; the result column is named cNew, or COLUMN_AGG */
METHOD GroupBy( xKeys, aAgg ) CLASS HFrame

   LOCAL aKeys := _HF_List( xKeys ), aKP := {}, aKN := {}, hGrp := { => }, aGrp := {}, i, k, c, x, o, a, aIdx, aVal, n

   FOR EACH x IN aKeys
      AAdd( aKP, ::ColPos( x ) )
      AAdd( aKN, ::aNames[ ATail( aKP ) ] )
   NEXT
   IF ! HB_ISARRAY( aAgg )
      aAgg := {}
   ELSEIF Len( aAgg ) >= 2 .AND. HB_ISSTRING( aAgg[ 1 ] ) .AND. HB_ISSTRING( aAgg[ 2 ] ) .AND. ! HB_ISARRAY( aAgg[ 1 ] )
      aAgg := { aAgg }
   ENDIF
   FOR i := 1 TO ::Rows()
      k := ""
      FOR EACH c IN aKP
         k += _HF_KeyPart( ::aCols[ c ][ i ] )
      NEXT
      IF hb_HHasKey( hGrp, k )
         AAdd( aGrp[ hGrp[ k ] ], i )
      ELSE
         AAdd( aGrp, { i } )
         hGrp[ k ] := Len( aGrp )
      ENDIF
   NEXT

   o := ::Empty_()
   FOR EACH c IN aKP
      AAdd( o:aNames, ::aNames[ c ] )
      a := {}
      FOR EACH aIdx IN aGrp
         AAdd( a, ::aCols[ c ][ aIdx[ 1 ] ] )
      NEXT
      AAdd( o:aCols, a )
   NEXT
   FOR EACH x IN aAgg
      IF x[ 1 ] == "*"
         n := 0
      ELSE
         n := ::ColPos( x[ 1 ] )
      ENDIF
      AAdd( o:aNames, iif( Len( x ) >= 3 .AND. HB_ISSTRING( x[ 3 ] ), x[ 3 ], ;
                           iif( n == 0, Lower( x[ 2 ] ), ::aNames[ n ] + "_" + Upper( x[ 2 ] ) ) ) )
      a := {}
      FOR EACH aIdx IN aGrp
         aVal := Array( Len( aIdx ) )
         FOR i := 1 TO Len( aIdx )
            aVal[ i ] := iif( n == 0, 1, ::aCols[ n ][ aIdx[ i ] ] )
         NEXT
         AAdd( a, _HF_Agg( aVal, x[ 2 ] ) )
      NEXT
      AAdd( o:aCols, a )
   NEXT

   /* groups in the order of the keys, as pandas */
   RETURN o:Sort( aKN )

/* pivot table: rows = distinct values of cRow, columns = distinct values of cCol,
   cells = cAgg (default "sum") of cValue; xFill for empty cells (default NIL) */
METHOD Pivot( cRow, cCol, cValue, cAgg, xFill ) CLASS HFrame

   LOCAL nR := ::ColPos( cRow ), nC := ::ColPos( cCol ), nV := ::ColPos( cValue )
   LOCAL aRK := ::Unique( nR ), aCK := ::Unique( nC ), hR := { => }, hC := { => }, aCell, i, j, o, a, x, r

   cAgg := hb_defaultValue( cAgg, "sum" )
   FOR EACH x IN aRK
      hR[ _HF_KeyPart( x ) ] := x:__enumIndex()
   NEXT
   FOR EACH x IN aCK
      hC[ _HF_KeyPart( x ) ] := x:__enumIndex()
   NEXT
   aCell := Array( Len( aRK ), Len( aCK ) )
   FOR i := 1 TO ::Rows()
      IF ::aCols[ nR ][ i ] == NIL .OR. ::aCols[ nC ][ i ] == NIL
         LOOP
      ENDIF
      r := hR[ _HF_KeyPart( ::aCols[ nR ][ i ] ) ]
      j := hC[ _HF_KeyPart( ::aCols[ nC ][ i ] ) ]
      IF aCell[ r ][ j ] == NIL
         aCell[ r ][ j ] := {}
      ENDIF
      AAdd( aCell[ r ][ j ], ::aCols[ nV ][ i ] )
   NEXT
   o := ::Empty_()
   AAdd( o:aNames, ::aNames[ nR ] )
   AAdd( o:aCols, aRK )
   FOR j := 1 TO Len( aCK )
      AAdd( o:aNames, _HF_Str( aCK[ j ] ) )
      a := Array( Len( aRK ) )
      FOR i := 1 TO Len( aRK )
         a[ i ] := iif( aCell[ i ][ j ] == NIL, xFill, _HF_Agg( aCell[ i ][ j ], cAgg ) )
      NEXT
      AAdd( o:aCols, a )
   NEXT

   RETURN o

/* Join( oRight, "CUSTOMER_ID" [, "inner" | "left" | "right" | "outer" ] [, cRightKey ] )
   keys: one column or an array of columns; the right columns with a name of the left
   table get the suffix "_R" */
METHOD Join( oRight, xOn, cHow, xRightOn ) CLASS HFrame

   LOCAL aLK := {}, aRK := {}, x, hIdx := { => }, i, j, k, aPairs := {}, aUsed, o, a, aRCol := {}, n, cName

   cHow := Lower( hb_defaultValue( cHow, "inner" ) )
   FOR EACH x IN _HF_List( xOn )
      AAdd( aLK, ::ColPos( x ) )
   NEXT
   FOR EACH x IN _HF_List( hb_defaultValue( xRightOn, xOn ) )
      AAdd( aRK, oRight:ColPos( x ) )
   NEXT
   FOR i := 1 TO oRight:Rows()
      k := ""
      FOR EACH x IN aRK
         k += _HF_KeyPart( oRight:aCols[ x ][ i ] )
      NEXT
      IF hb_HHasKey( hIdx, k )
         AAdd( hIdx[ k ], i )
      ELSE
         hIdx[ k ] := { i }
      ENDIF
   NEXT
   aUsed := AFill( Array( oRight:Rows() ), .F. )
   FOR i := 1 TO ::Rows()
      k := ""
      FOR EACH x IN aLK
         k += _HF_KeyPart( ::aCols[ x ][ i ] )
      NEXT
      IF hb_HHasKey( hIdx, k )
         FOR EACH j IN hIdx[ k ]
            AAdd( aPairs, { i, j } )
            aUsed[ j ] := .T.
         NEXT
      ELSEIF cHow == "left" .OR. cHow == "outer"
         AAdd( aPairs, { i, 0 } )
      ENDIF
   NEXT
   IF cHow == "right" .OR. cHow == "outer"
      FOR j := 1 TO oRight:Rows()
         IF ! aUsed[ j ]
            AAdd( aPairs, { 0, j } )
         ENDIF
      NEXT
      IF cHow == "right"            /* right join: in the order of the right table */
         ASort( aPairs,,, {| a, b | iif( a[ 2 ] == b[ 2 ], a[ 1 ] < b[ 1 ], a[ 2 ] < b[ 2 ] ) } )
      ENDIF
   ENDIF

   o := ::Empty_()
   FOR EACH x IN ::aCols
      n := x:__enumIndex()
      AAdd( o:aNames, ::aNames[ n ] )
      a := Array( Len( aPairs ) )
      k := AScan( aLK, n )
      FOR i := 1 TO Len( aPairs )
         IF aPairs[ i ][ 1 ] > 0
            a[ i ] := x[ aPairs[ i ][ 1 ] ]
         ELSEIF k > 0                 /* key of a row only on the right */
            a[ i ] := oRight:aCols[ aRK[ k ] ][ aPairs[ i ][ 2 ] ]
         ENDIF
      NEXT
      AAdd( o:aCols, a )
   NEXT
   FOR EACH x IN oRight:aCols
      n := x:__enumIndex()
      IF AScan( aRK, n ) > 0 .AND. hb_defaultValue( xRightOn, xOn ) == xOn
         LOOP                          /* same key names: the key column once */
      ENDIF
      cName := oRight:aNames[ n ]
      IF o:ColPos( cName, .F. ) > 0
         cName += "_R"
      ENDIF
      AAdd( aRCol, cName )
      AAdd( o:aNames, cName )
      a := Array( Len( aPairs ) )
      FOR i := 1 TO Len( aPairs )
         IF aPairs[ i ][ 2 ] > 0
            a[ i ] := x[ aPairs[ i ][ 2 ] ]
         ENDIF
      NEXT
      AAdd( o:aCols, a )
   NEXT

   RETURN o

/* count, mean, std, min, 25%, 50%, 75%, max of the numeric columns */
METHOD Describe( xCols ) CLASS HFrame

   LOCAL o := ::Empty_(), aStat := { "count", "mean", "std", "min", "25%", "50%", "75%", "max" }, x, n, a, aS, c

   o:aNames := { "" }
   o:aCols := { aStat }
   IF xCols == NIL
      xCols := {}
      FOR EACH c IN ::aCols
         IF AScan( c, {| v | HB_ISNUMERIC( v ) } ) > 0 .AND. AScan( c, {| v | v != NIL .AND. ! HB_ISNUMERIC( v ) } ) == 0
            AAdd( xCols, c:__enumIndex() )
         ENDIF
      NEXT
   ENDIF
   FOR EACH x IN _HF_List( xCols )
      n := ::ColPos( x )
      a := _HF_Nums( ::aCols[ n ] )
      aS := _HF_Sorted( a )
      AAdd( o:aNames, ::aNames[ n ] )
      AAdd( o:aCols, { Len( a ), _HF_Agg( a, "mean" ), _HF_Agg( a, "std" ), _HF_Agg( a, "min" ), ;
                       _HF_Quant( aS, 0.25 ), _HF_Quant( aS, 0.5 ), _HF_Quant( aS, 0.75 ), _HF_Agg( a, "max" ) } )
   NEXT

   RETURN o

/* how many times each value appears, most frequent first */
METHOD ValueCounts( xCol ) CLASS HFrame

   LOCAL n := ::ColPos( xCol )

   RETURN ::GroupBy( n, { { "*", "size", "COUNT" } } ):Sort( { "COUNT", ::aNames[ n ] }, { .T., .F. } )

/* distinct values, sorted (NIL left out) */
METHOD Unique( xCol ) CLASS HFrame

   LOCAL h := { => }, a := {}, x

   FOR EACH x IN ::aCols[ ::ColPos( xCol ) ]
      IF x != NIL .AND. ! hb_HHasKey( h, _HF_KeyPart( x ) )
         h[ _HF_KeyPart( x ) ] := NIL
         AAdd( a, x )
      ENDIF
   NEXT

   RETURN _HF_Sorted( a )

METHOD Agg( xCol, cAgg ) CLASS HFrame
   RETURN _HF_Agg( ::aCols[ ::ColPos( xCol ) ], cAgg )

/* running sum (NIL stays NIL) */
METHOD CumSum( xCol ) CLASS HFrame

   LOCAL a := ::Col( xCol ), nSum := 0, i

   FOR i := 1 TO Len( a )
      IF HB_ISNUMERIC( a[ i ] )
         nSum += a[ i ]
         a[ i ] := nSum
      ENDIF
   NEXT

   RETURN a

/* value minus the value nLag rows before */
METHOD Diff( xCol, nLag ) CLASS HFrame

   LOCAL c := ::aCols[ ::ColPos( xCol ) ], a := Array( Len( c ) ), i

   nLag := hb_defaultValue( nLag, 1 )
   FOR i := nLag + 1 TO Len( c )
      IF HB_ISNUMERIC( c[ i ] ) .AND. HB_ISNUMERIC( c[ i - nLag ] )
         a[ i ] := c[ i ] - c[ i - nLag ]
      ENDIF
   NEXT

   RETURN a

/* change against nLag rows before, in percent */
METHOD PctChange( xCol, nLag ) CLASS HFrame

   LOCAL c := ::aCols[ ::ColPos( xCol ) ], a := Array( Len( c ) ), i

   nLag := hb_defaultValue( nLag, 1 )
   FOR i := nLag + 1 TO Len( c )
      IF HB_ISNUMERIC( c[ i ] ) .AND. HB_ISNUMERIC( c[ i - nLag ] ) .AND. c[ i - nLag ] != 0
         a[ i ] := ( c[ i ] - c[ i - nLag ] ) / c[ i - nLag ] * 100
      ENDIF
   NEXT

   RETURN a

/* moving aggregate over the last nWindow rows (moving average: cAgg "mean") */
METHOD Rolling( xCol, nWindow, cAgg ) CLASS HFrame

   LOCAL c := ::aCols[ ::ColPos( xCol ) ], a := Array( Len( c ) ), i

   cAgg := hb_defaultValue( cAgg, "mean" )
   FOR i := nWindow TO Len( c )
      a[ i ] := _HF_Agg( ASize( ACopy( c, Array( nWindow ), i - nWindow + 1, nWindow ), nWindow ), cAgg )
   NEXT

   RETURN a

/* rows without missing values (in xCols, default all columns) */
METHOD DropNA( xCols ) CLASS HFrame

   LOCAL aC := {}, x, aIdx := {}, i, lOk

   FOR EACH x IN iif( xCols == NIL, ::aNames, _HF_List( xCols ) )
      AAdd( aC, ::aCols[ ::ColPos( x ) ] )
   NEXT
   FOR i := 1 TO ::Rows()
      lOk := .T.
      FOR EACH x IN aC
         IF x[ i ] == NIL
            lOk := .F.
            EXIT
         ENDIF
      NEXT
      IF lOk
         AAdd( aIdx, i )
      ENDIF
   NEXT

   RETURN ::Take( aIdx )

METHOD FillNA( xCols, xValue ) CLASS HFrame

   LOCAL x, c

   FOR EACH x IN iif( xCols == NIL, ::aNames, _HF_List( xCols ) )
      c := ::aCols[ ::ColPos( x ) ]
      AEval( c, {| v, i | iif( v == NIL, c[ i ] := xValue, NIL ) } )
   NEXT

   RETURN Self

/* bBlock( hRow, nRow ) for every row */
METHOD Eval( bBlock ) CLASS HFrame

   LOCAL i

   FOR i := 1 TO ::Rows()
      Eval( bBlock, ::Row( i ), i )
   NEXT

   RETURN Self

/* rows as arrays; lHeader: the names as the first row */
METHOD ToArray( lHeader ) CLASS HFrame

   LOCAL a := {}, i, r, c

   IF hb_defaultValue( lHeader, .F. )
      AAdd( a, AClone( ::aNames ) )
   ENDIF
   FOR i := 1 TO ::Rows()
      r := Array( Len( ::aCols ) )
      FOR EACH c IN ::aCols
         r[ c:__enumIndex() ] := c[ i ]
      NEXT
      AAdd( a, r )
   NEXT

   RETURN a

METHOD ToHashes() CLASS HFrame

   LOCAL a := Array( ::Rows() ), i

   FOR i := 1 TO Len( a )
      a[ i ] := ::Row( i )
   NEXT

   RETURN a

/* { aCategories, aSeries } for HPChart():New( cTitle, cType, a[ 1 ], a[ 2 ] ) of hbplot */
METHOD ToSeries( xCat, xValues ) CLASS HFrame

   LOCAL aSer := {}, x, aCat := {}

   IF xCat != NIL
      aCat := AClone( ::aCols[ ::ColPos( xCat ) ] )
      AEval( aCat, {| v, i | aCat[ i ] := _HF_Str( v ) } )
   ENDIF
   IF xValues == NIL
      xValues := {}
      FOR EACH x IN ::aNames
         IF xCat == NIL .OR. x:__enumIndex() != ::ColPos( xCat )
            AAdd( xValues, x )
         ENDIF
      NEXT
   ENDIF
   FOR EACH x IN _HF_List( xValues )
      AAdd( aSer, { ::aNames[ ::ColPos( x ) ], AClone( ::aCols[ ::ColPos( x ) ] ) } )
   NEXT

   RETURN { aCat, aSer }

/* the table as text; long tables: first and last rows (default 20 rows) */
METHOD ToString( nMaxRows ) CLASS HFrame

   LOCAL aIdx := {}, nRows := ::Rows(), i, aOut := {}, aW, aRight, c, cLine, x, aCell, nIdxW, aDec

   nMaxRows := hb_defaultValue( nMaxRows, 20 )
   IF nRows <= nMaxRows
      FOR i := 1 TO nRows
         AAdd( aIdx, i )
      NEXT
   ELSE
      FOR i := 1 TO Int( nMaxRows / 2 )
         AAdd( aIdx, i )
      NEXT
      AAdd( aIdx, 0 )
      FOR i := nRows - Int( nMaxRows / 2 ) + 1 TO nRows
         AAdd( aIdx, i )
      NEXT
   ENDIF
   aW := Array( Len( ::aCols ) )
   aRight := Array( Len( ::aCols ) )
   aDec := Array( Len( ::aCols ) )
   aCell := Array( Len( aIdx ) )
   FOR EACH c IN ::aCols
      x := c:__enumIndex()
      aRight[ x ] := AScan( c, {| v | v != NIL .AND. ! HB_ISNUMERIC( v ) } ) == 0
      aDec[ x ] := iif( AScan( c, {| v | HB_ISNUMERIC( v ) .AND. v != Int( v ) } ) > 0, 2, 0 )
      aW[ x ] := hb_utf8Len( ::aNames[ x ] )
   NEXT
   FOR EACH i IN aIdx
      aCell[ i:__enumIndex() ] := Array( Len( ::aCols ) )
      FOR EACH c IN ::aCols
         x := c:__enumIndex()
         aCell[ i:__enumIndex() ][ x ] := iif( i == 0, "...", _HF_Cell( c[ i ], aDec[ x ], ::cDecPoint, ::cThousand ) )
         aW[ x ] := Min( 40, Max( aW[ x ], hb_utf8Len( aCell[ i:__enumIndex() ][ x ] ) ) )
      NEXT
   NEXT
   nIdxW := Len( hb_ntos( nRows ) )
   cLine := Space( nIdxW )
   FOR EACH c IN ::aNames
      cLine += "  " + _HF_Pad( c, aW[ c:__enumIndex() ], aRight[ c:__enumIndex() ] )
   NEXT
   AAdd( aOut, cLine )
   FOR EACH i IN aIdx
      cLine := iif( i == 0, PadL( "...", nIdxW ), PadL( hb_ntos( i ), nIdxW ) )
      FOR EACH c IN aCell[ i:__enumIndex() ]
         cLine += "  " + _HF_Pad( c, aW[ c:__enumIndex() ], aRight[ c:__enumIndex() ] )
      NEXT
      AAdd( aOut, cLine )
   NEXT
   AAdd( aOut, "[" + hb_ntos( nRows ) + " rows x " + hb_ntos( Len( ::aCols ) ) + " columns]" )

   cLine := ""
   AEval( aOut, {| s | cLine += RTrim( s ) + hb_eol() } )

   RETURN cLine

/* CSV text: names in the first row; numbers with cDecPoint, dates yyyy-mm-dd */
METHOD ToCSV( cDelim ) CLASS HFrame

   LOCAL c := "", i, x, cRow

   cDelim := hb_defaultValue( cDelim, iif( ::cDecPoint == ",", ";", "," ) )
   cRow := ""
   FOR EACH x IN ::aNames
      cRow += iif( x:__enumIndex() > 1, cDelim, "" ) + _HF_CSVField( x, cDelim )
   NEXT
   c += cRow + Chr( 13 ) + Chr( 10 )
   FOR i := 1 TO ::Rows()
      cRow := ""
      FOR EACH x IN ::aCols
         cRow += iif( x:__enumIndex() > 1, cDelim, "" ) + _HF_CSVValue( x[ i ], cDelim, ::cDecPoint )
      NEXT
      c += cRow + Chr( 13 ) + Chr( 10 )
   NEXT

   RETURN c

METHOD ToHTML() CLASS HFrame

   LOCAL c := '<table class="hbframe">' + hb_eol() + "<thead><tr>", i, x, aDec := {}

   FOR EACH x IN ::aCols
      AAdd( aDec, iif( AScan( x, {| v | HB_ISNUMERIC( v ) .AND. v != Int( v ) } ) > 0, 2, 0 ) )
   NEXT
   FOR EACH x IN ::aNames
      c += "<th>" + _HF_HTML( x ) + "</th>"
   NEXT
   c += "</tr></thead>" + hb_eol() + "<tbody>" + hb_eol()
   FOR i := 1 TO ::Rows()
      c += "<tr>"
      FOR EACH x IN ::aCols
         c += iif( HB_ISNUMERIC( x[ i ] ), '<td style="text-align:right">', "<td>" ) + ;
              _HF_HTML( _HF_Cell( x[ i ], aDec[ x:__enumIndex() ], ::cDecPoint, ::cThousand ) ) + "</td>"
      NEXT
      c += "</tr>" + hb_eol()
   NEXT

   RETURN c + "</tbody></table>" + hb_eol()

/* DBF with a structure found from the values (character, numeric, date, logical) */
METHOD SaveDBF( cFile ) CLASS HFrame

   LOCAL aStru := {}, c, x, cType, nLen, nDec, nInt, i, nOld := Select(), cAlias

   FOR EACH c IN ::aCols
      cType := NIL
      nLen := 1
      nDec := 0
      nInt := 1
      FOR EACH x IN c
         DO CASE
         CASE x == NIL
         CASE HB_ISNUMERIC( x )
            cType := iif( cType == NIL .OR. cType == "N", "N", "C" )
            nInt := Max( nInt, Len( hb_ntos( Int( Abs( x ) ) ) ) + iif( x < 0, 1, 0 ) )
            nDec := Max( nDec, _HF_Decimals( x ) )
         CASE HB_ISDATE( x )
            cType := iif( cType == NIL .OR. cType == "D", "D", "C" )
         CASE HB_ISLOGICAL( x )
            cType := iif( cType == NIL .OR. cType == "L", "L", "C" )
         OTHERWISE
            cType := "C"
         ENDCASE
         IF cType == "C"
            nLen := Max( nLen, hb_BLen( _HF_Str( x ) ) )
         ENDIF
      NEXT
      DO CASE
      CASE cType == "N"
         AAdd( aStru, { _HF_FieldName( ::aNames[ c:__enumIndex() ], aStru ), "N", Min( 19, nInt + iif( nDec > 0, nDec + 1, 0 ) ), nDec } )
      CASE cType == "D"
         AAdd( aStru, { _HF_FieldName( ::aNames[ c:__enumIndex() ], aStru ), "D", 8, 0 } )
      CASE cType == "L"
         AAdd( aStru, { _HF_FieldName( ::aNames[ c:__enumIndex() ], aStru ), "L", 1, 0 } )
      OTHERWISE
         AAdd( aStru, { _HF_FieldName( ::aNames[ c:__enumIndex() ], aStru ), "C", Min( 254, nLen ), 0 } )
      ENDCASE
   NEXT
   dbCreate( cFile, aStru )
   cAlias := "HF" + hb_ntos( hb_RandomInt( 100000, 999999 ) )
   dbUseArea( .T.,, cFile, cAlias, .F. )
   FOR i := 1 TO ::Rows()
      ( cAlias )->( dbAppend() )
      FOR EACH c IN ::aCols
         x := c[ i ]
         IF x != NIL
            IF aStru[ c:__enumIndex() ][ 2 ] == "C" .AND. ! HB_ISSTRING( x )
               x := _HF_Str( x )
            ENDIF
            ( cAlias )->( FieldPut( c:__enumIndex(), x ) )
         ENDIF
      NEXT
   NEXT
   ( cAlias )->( dbCloseArea() )
   dbSelectArea( nOld )

   RETURN .T.

/* ---------------------------------------------------------------- creation */

/* from rows: HF_FromArray( { { 1, "a" }, { 2, "b" } }, { "N", "C" } );
   without names: the first row has them */
FUNCTION HF_FromArray( aRows, aNames )

   IF aNames == NIL .AND. ! Empty( aRows )
      RETURN HFrame():New( aRows[ 1 ], hb_ADel( AClone( aRows ), 1, .T. ) )
   ENDIF

   RETURN HFrame():New( aNames, aRows )

/* from an array of hashes; the columns: the keys of all of them, in order */
FUNCTION HF_FromHashes( aHashes )

   LOCAL o, h, k, aNames := {}

   FOR EACH h IN aHashes
      FOR EACH k IN hb_HKeys( h )
         IF AScan( aNames, {| x | Upper( x ) == Upper( _HF_Str( k ) ) } ) == 0
            AAdd( aNames, _HF_Str( k ) )
         ENDIF
      NEXT
   NEXT
   o := HFrame():New( aNames )
   FOR EACH h IN aHashes
      o:AddRow( h )
   NEXT

   RETURN o

/* from columns: HF_FromColumns( { "N" => { 1, 2 }, "C" => { "a", "b" } } ) */
FUNCTION HF_FromColumns( hCols )

   LOCAL o := HFrame():New(), x

   FOR EACH x IN hCols
      o:AddCol( _HF_Str( x:__enumKey() ), x )
   NEXT

   RETURN o

/* from a DBF file or an open work area (alias): all fields or aFields, rows where bFor;
   character fields are trimmed on the right */
FUNCTION HF_FromDBF( xSource, aFields, bFor )

   LOCAL nOld := Select(), cAlias, lOpen := .F., o, aPos := {}, x, i, aRow, cErr

   IF HB_ISSTRING( xSource ) .AND. Select( xSource ) > 0
      cAlias := xSource
   ELSEIF HB_ISNUMERIC( xSource )
      cAlias := Alias( xSource )
   ELSE
      cAlias := "HF" + hb_ntos( hb_RandomInt( 100000, 999999 ) )
      BEGIN SEQUENCE WITH {| e | Break( e ) }
         dbUseArea( .T.,, xSource, cAlias, .T., .T. )
         lOpen := .T.
      RECOVER USING cErr
         dbSelectArea( nOld )
         _HF_Error( "cannot open " + _HF_Str( xSource ) )
      END SEQUENCE
   ENDIF
   dbSelectArea( cAlias )
   IF aFields == NIL
      aFields := {}
      FOR i := 1 TO FCount()
         AAdd( aFields, FieldName( i ) )
      NEXT
   ENDIF
   FOR EACH x IN aFields
      IF ( i := FieldPos( x ) ) == 0
         _HF_Error( "field not found: " + x )
      ENDIF
      AAdd( aPos, i )
   NEXT
   o := HFrame():New( aFields )
   IF ! lOpen
      i := RecNo()
   ENDIF
   dbGoTop()
   DO WHILE ! Eof()
      IF bFor == NIL .OR. Eval( bFor )
         aRow := Array( Len( aPos ) )
         FOR EACH x IN aPos
            aRow[ x:__enumIndex() ] := FieldGet( x )
            IF HB_ISSTRING( aRow[ x:__enumIndex() ] )
               aRow[ x:__enumIndex() ] := RTrim( aRow[ x:__enumIndex() ] )
            ENDIF
         NEXT
         o:AddRow( aRow )
      ENDIF
      dbSkip()
   ENDDO
   IF lOpen
      dbCloseArea()
   ELSE
      dbGoto( i )
   ENDIF
   dbSelectArea( nOld )
   HB_SYMBOL_UNUSED( cErr )

   RETURN o

/* from a CSV file (or text with lText); the delimiter is found when not given
   (; , tab |); numbers (cDecPoint "." or ","), dates yyyy-mm-dd and dd.mm.yyyy are
   recognized per column; empty field = NIL */
FUNCTION HF_FromCSV( cFile, cDelim, lHeader, cDecPoint, lText )

   LOCAL cText := iif( hb_defaultValue( lText, .F. ), cFile, hb_MemoRead( cFile ) ), aLines, aRows := {}, cLine, aNames
   LOCAL o, i, x, nCols := 0, cPend := NIL, c

   IF hb_BLeft( cText, 3 ) == hb_BChar( 0xEF ) + hb_BChar( 0xBB ) + hb_BChar( 0xBF )
      cText := hb_BSubStr( cText, 4 )
   ENDIF
   cText := StrTran( cText, Chr( 13 ) + Chr( 10 ), Chr( 10 ) )
   aLines := hb_ATokens( cText, Chr( 10 ) )
   IF cDelim == NIL
      cDelim := ","
      i := 0
      FOR EACH c IN { ";", ",", Chr( 9 ), "|" }
         IF ! Empty( aLines ) .AND. Occurs_( c, aLines[ 1 ] ) > i
            i := Occurs_( c, aLines[ 1 ] )
            cDelim := c
         ENDIF
      NEXT
   ENDIF
   FOR EACH cLine IN aLines
      IF cPend != NIL                 /* a quoted field over more lines */
         cLine := cPend + Chr( 10 ) + cLine
         cPend := NIL
      ENDIF
      IF '"' $ cLine
         IF Occurs_( '"', cLine ) % 2 == 1
            cPend := cLine
            LOOP
         ENDIF
         AAdd( aRows, _HF_CSVSplit( cLine, cDelim ) )
      ELSEIF ! Empty( cLine ) .OR. ! cLine:__enumIsLast()
         AAdd( aRows, hb_ATokens( cLine, cDelim ) )
      ENDIF
   NEXT
   DO WHILE ! Empty( aRows ) .AND. Len( ATail( aRows ) ) == 1 .AND. Empty( ATail( aRows )[ 1 ] )
      ASize( aRows, Len( aRows ) - 1 )
   ENDDO
   AEval( aRows, {| r | nCols := Max( nCols, Len( r ) ) } )
   IF hb_defaultValue( lHeader, .T. ) .AND. ! Empty( aRows )
      aNames := aRows[ 1 ]
      hb_ADel( aRows, 1, .T. )
   ELSE
      aNames := {}
   ENDIF
   ASize( aNames, nCols )
   FOR i := 1 TO nCols
      aNames[ i ] := iif( Empty( aNames[ i ] ), "COL" + hb_ntos( i ), AllTrim( aNames[ i ] ) )
   NEXT
   o := HFrame():New( aNames, aRows )
   FOR EACH x IN o:aCols
      _HF_TypeColumn( x, hb_defaultValue( cDecPoint, "." ) )
   NEXT

   RETURN o

/* rows of several tables with the same columns (by name) */
FUNCTION HF_Concat( aFrames )

   LOCAL o, f, x, n, c

   IF Empty( aFrames )
      RETURN HFrame():New()
   ENDIF
   o := aFrames[ 1 ]:Clone()
   FOR EACH f IN aFrames
      IF f:__enumIndex() == 1
         LOOP
      ENDIF
      FOR EACH x IN f:aNames
         IF o:ColPos( x, .F. ) == 0
            o:AddCol( x, NIL )
         ENDIF
      NEXT
      FOR EACH x IN o:aNames
         n := f:ColPos( x, .F. )
         c := o:aCols[ x:__enumIndex() ]
         IF n > 0
            AEval( f:aCols[ n ], {| v | AAdd( c, v ) } )
         ELSE
            ASize( c, Len( c ) + f:Rows() )
         ENDIF
      NEXT
   NEXT

   RETURN o

/* ---------------------------------------------------------------- helpers */

STATIC PROCEDURE _HF_Error( cText )

   LOCAL oErr := ErrorNew()

   oErr:severity := ES_ERROR
   oErr:genCode := EG_ARG
   oErr:subSystem := "HBFRAME"
   oErr:subCode := 1
   oErr:description := cText
   oErr:canDefault := .F.
   Eval( ErrorBlock(), oErr )

   RETURN

STATIC FUNCTION _AGet( a, n )
   RETURN iif( Len( a ) >= n, a[ n ], NIL )

/* one column or many -> array */
STATIC FUNCTION _HF_List( x )
   RETURN iif( HB_ISARRAY( x ), x, { x } )

STATIC FUNCTION _HF_HGetCI( h, cKey )

   LOCAL k

   FOR EACH k IN hb_HKeys( h )
      IF Upper( _HF_Str( k ) ) == Upper( cKey )
         RETURN h[ k ]
      ENDIF
   NEXT

   RETURN NIL

STATIC FUNCTION Occurs_( cSub, c )

   LOCAL n := 0, nAt := 0

   DO WHILE ( nAt := hb_At( cSub, c, nAt + 1 ) ) > 0
      n++
   ENDDO

   RETURN n

STATIC FUNCTION _HF_Str( x )

   SWITCH ValType( x )
   CASE "C" ; CASE "M" ; RETURN x
   CASE "N" ; RETURN hb_ntos( x )
   CASE "D" ; RETURN iif( Empty( x ), "", hb_DToC( x, "yyyy-mm-dd" ) )
   CASE "T" ; RETURN hb_TToC( x, "yyyy-mm-dd", "hh:mm:ss" )
   CASE "L" ; RETURN iif( x, "T", "F" )
   ENDSWITCH

   RETURN ""

/* part of a hash key that keeps the type: 1 and "1" are different keys */
STATIC FUNCTION _HF_KeyPart( x )
   RETURN ValType( x ) + _HF_Str( x ) + Chr( 1 )

/* sort order of texts: NIL = bytes (codepage), "SR" = Serbian alphabet
   (A B C Č Ć D Dž Đ ... S Š ... Z Ž, Latin and Cyrillic, upper case = lower case) */
FUNCTION HF_Collation( cName )

   LOCAL cOld := iif( s_hColl == NIL, NIL, "SR" ), aLat, aCyr, i, c, n

   IF HB_ISSTRING( cName ) .AND. Upper( cName ) == "SR"
      /* every letter -> its place in the alphabet as 2 bytes */
      aLat := { "A", "B", "C", "Č", "Ć", "D", "DŽ", "Đ", "E", "F", "G", "H", "I", "J", "K", "L", "LJ", "M", ;
                "N", "NJ", "O", "P", "Q", "R", "S", "Š", "T", "U", "V", "W", "X", "Y", "Z", "Ž" }
      aCyr := { "А", "Б", "Ц", "Ч", "Ћ", "Д", "Џ", "Ђ", "Е", "Ф", "Г", "Х", "И", "Ј", "К", "Л", "Љ", "М", ;
                "Н", "Њ", "О", "П", "", "Р", "С", "Ш", "Т", "У", "В", "", "", "", "З", "Ж" }
      s_hColl := { => }
      FOR i := 1 TO Len( aLat )
         c := Chr( 65 ) + Chr( 64 + i )
         IF hb_utf8Len( aLat[ i ] ) == 1
            s_hColl[ aLat[ i ] ] := c
            s_hColl[ _HF_Lower( aLat[ i ] ) ] := c
         ENDIF
         IF ! Empty( aCyr[ i ] )
            s_hColl[ aCyr[ i ] ] := c
            s_hColl[ _HF_Lower( aCyr[ i ] ) ] := c
         ENDIF
      NEXT
      FOR n := 0 TO 9
         s_hColl[ hb_ntos( n ) ] := Chr( 48 ) + Chr( 48 + n )
      NEXT
   ELSE
      s_hColl := NIL
   ENDIF

   RETURN cOld

STATIC FUNCTION _HF_Lower( c )

   LOCAL n := hb_utf8Asc( c )

   DO CASE
   CASE n >= 0x410 .AND. n <= 0x42F
      RETURN hb_utf8Chr( n + 0x20 )
   CASE n >= 0x400 .AND. n <= 0x40F
      RETURN hb_utf8Chr( n + 0x50 )
   CASE n == 0x10C .OR. n == 0x106 .OR. n == 0x110 .OR. n == 0x160 .OR. n == 0x17D
      RETURN hb_utf8Chr( n + 1 )
   ENDCASE

   RETURN Lower( c )

/* sort key of a text in the chosen collation */
STATIC FUNCTION _HF_Coll( c )

   LOCAL cKey := "", i, ch, n, k

   IF s_hColl == NIL
      RETURN c
   ENDIF
   n := hb_utf8Len( c )
   FOR i := 1 TO n
      ch := hb_utf8SubStr( c, i, 1 )
      IF i < n .AND. Upper( ch ) $ "DLN"          /* digraphs Dž, Lj, Nj = Џ, Љ, Њ */
         k := hb_utf8SubStr( c, i + 1, 1 )
         IF Upper( ch ) == "D" .AND. ( k == "ž" .OR. k == "Ž" )
            cKey += s_hColl[ "Џ" ]
            i++
            LOOP
         ELSEIF ( Upper( ch ) == "L" .OR. Upper( ch ) == "N" ) .AND. ( k == "j" .OR. k == "J" )
            cKey += s_hColl[ iif( Upper( ch ) == "L", "Љ", "Њ" ) ]
            i++
            LOOP
         ENDIF
      ENDIF
      cKey += iif( hb_HHasKey( s_hColl, ch ), s_hColl[ ch ], Chr( 32 ) + ch )
   NEXT

   RETURN cKey

/* hash key of one value: the value itself when a hash can hold it */
STATIC FUNCTION _HF_HKey( x )

   SWITCH ValType( x )
   CASE "N" ; CASE "D" ; CASE "T"
      RETURN x
   CASE "C" ; CASE "M"
      RETURN "C" + x
   ENDSWITCH

   RETURN _HF_KeyPart( x )

/* a < b: NIL last, then by type, then by value */
STATIC FUNCTION _HF_Cmp( a, b )

   LOCAL ta := ValType( a ), tb := ValType( b )

   IF ta == "M"
      ta := "C"
   ENDIF
   IF tb == "M"
      tb := "C"
   ENDIF
   IF ta == "U" .OR. tb == "U"
      RETURN iif( ta == tb, 0, iif( ta == "U", 1, -1 ) )
   ENDIF
   IF !( ta == tb )
      RETURN iif( ta < tb, -1, 1 )
   ENDIF
   IF ta == "L"
      RETURN iif( a == b, 0, iif( b, -1, 1 ) )
   ENDIF
   IF ta == "C"
      RETURN iif( a == b, 0, iif( a < b, -1, 1 ) )
   ENDIF

   RETURN iif( a == b, 0, iif( a < b, -1, 1 ) )

/* numbers that sort as the values of a column: numbers and dates as they are,
   texts by their rank (built-in ASort(), the order of the codepage), NIL last */
STATIC FUNCTION _HF_SortCodes( aCol, lDesc )

   LOCAL a := Array( Len( aCol ) ), cType := NIL, x, t, lMixed := .F., aS, nW, i, nRank, cPrev, c, h, aU
   LOCAL nLast := 10 ^ 300

   FOR EACH x IN aCol
      IF x != NIL
         t := iif( ValType( x ) == "M", "C", ValType( x ) )
         IF cType == NIL
            cType := t
         ELSEIF !( t == cType )
            lMixed := .T.
            EXIT
         ENDIF
      ENDIF
   NEXT
   DO CASE
   CASE lMixed                          /* rare: different types in one column */
      aU := {}
      h := { => }
      FOR EACH x IN aCol
         IF x != NIL .AND. ! hb_HHasKey( h, _HF_HKey( x ) )
            h[ _HF_HKey( x ) ] := NIL
            AAdd( aU, x )
         ENDIF
      NEXT
      FOR EACH x IN _HF_Sorted( aU )
         h[ _HF_HKey( x ) ] := x:__enumIndex()
      NEXT
      FOR EACH x IN aCol
         a[ x:__enumIndex() ] := iif( x == NIL, NIL, h[ _HF_HKey( x ) ] )
      NEXT
   CASE cType == "N"
      ACopy( aCol, a )
   CASE cType == "D"
      AEval( aCol, {| v, n | a[ n ] := iif( v == NIL, NIL, v - 0d19000101 ) } )
   CASE cType == "T"
      AEval( aCol, {| v, n | a[ n ] := iif( v == NIL, NIL, v - hb_SToT( "19000101000000" ) ) } )
   CASE cType == "L"
      AEval( aCol, {| v, n | a[ n ] := iif( v == NIL, NIL, iif( v, 1, 0 ) ) } )
   CASE cType == "C"
      nW := Max( 7, Len( hb_ntos( Len( aCol ) ) ) )
      aS := {}
      FOR EACH x IN aCol
         IF x != NIL
            AAdd( aS, _HF_Coll( x ) + Chr( 0 ) + StrZero( x:__enumIndex(), nW ) )
         ENDIF
      NEXT
      ASort( aS )
      nRank := 0
      cPrev := NIL
      FOR EACH x IN aS
         c := hb_BLeft( x, hb_BLen( x ) - nW - 1 )
         IF cPrev == NIL .OR. !( c == cPrev )
            nRank++
            cPrev := c
         ENDIF
         a[ Val( hb_BRight( x, nW ) ) ] := nRank
      NEXT
   ENDCASE
   FOR i := 1 TO Len( a )
      IF a[ i ] == NIL .OR. ! HB_ISNUMERIC( a[ i ] )
         a[ i ] := nLast
      ELSEIF lDesc
         a[ i ] := -a[ i ]
      ENDIF
   NEXT

   RETURN a

/* sorted copy; one type without NIL: the built-in ASort() */
STATIC FUNCTION _HF_Sorted( a )

   LOCAL cType := NIL, x, lSame := .T.

   a := AClone( a )
   FOR EACH x IN a
      IF x == NIL
         lSame := .F.
         EXIT
      ENDIF
      IF cType == NIL
         cType := iif( ValType( x ) == "M", "C", ValType( x ) )
      ELSEIF !( cType == iif( ValType( x ) == "M", "C", ValType( x ) ) )
         lSame := .F.
         EXIT
      ENDIF
   NEXT
   IF lSame .AND. ( cType == "N" .OR. cType == "D" .OR. cType == "T" .OR. cType == "C" )
      IF cType == "C" .AND. s_hColl != NIL
         ASort( a,,, {| x, y | _HF_Coll( x ) < _HF_Coll( y ) } )
      ELSEIF cType == "C"
         ASort( a,,, {| x, y | x < y } )          /* exact byte order, not SET EXACT */
      ELSE
         ASort( a )
      ENDIF
   ELSE
      ASort( a,,, {| x, y | _HF_Cmp( x, y ) < 0 } )
   ENDIF

   RETURN a

STATIC FUNCTION _HF_Nums( a )

   LOCAL b := {}, x

   FOR EACH x IN a
      IF HB_ISNUMERIC( x )
         AAdd( b, x )
      ENDIF
   NEXT

   RETURN b

/* linear quantile of sorted numbers (as pandas) */
STATIC FUNCTION _HF_Quant( aS, q )

   LOCAL h, i

   IF Empty( aS )
      RETURN NIL
   ENDIF
   h := ( Len( aS ) - 1 ) * q + 1
   i := Int( h )
   IF i >= Len( aS )
      RETURN aS[ Len( aS ) ]
   ENDIF

   RETURN aS[ i ] + ( h - i ) * ( aS[ i + 1 ] - aS[ i ] )

STATIC FUNCTION _HF_Agg( a, cAgg )

   LOCAL n, x, nSum := 0, nCnt := 0, nMean, h, xRes := NIL

   cAgg := Lower( cAgg )
   SWITCH cAgg
   CASE "size"
      RETURN Len( a )
   CASE "count"
      AEval( a, {| v | iif( v != NIL, nCnt++, NIL ) } )
      RETURN nCnt
   CASE "first"
      n := AScan( a, {| v | v != NIL } )
      RETURN iif( n > 0, a[ n ], NIL )
   CASE "last"
      n := RAScan_( a )
      RETURN iif( n > 0, a[ n ], NIL )
   CASE "min"
   CASE "max"
      FOR EACH x IN a
         IF x != NIL .AND. ( xRes == NIL .OR. iif( cAgg == "min", _HF_Cmp( x, xRes ) < 0, _HF_Cmp( x, xRes ) > 0 ) )
            xRes := x
         ENDIF
      NEXT
      RETURN xRes
   CASE "nunique"
      h := { => }
      AEval( a, {| v | iif( v != NIL, h[ _HF_KeyPart( v ) ] := NIL, NIL ) } )
      RETURN Len( h )
   CASE "median"
      RETURN _HF_Quant( _HF_Sorted( _HF_Nums( a ) ), 0.5 )
   ENDSWITCH

   a := _HF_Nums( a )
   AEval( a, {| v | nSum += v } )
   SWITCH cAgg
   CASE "sum"
      RETURN nSum
   CASE "mean"
      RETURN iif( Empty( a ), NIL, nSum / Len( a ) )
   CASE "var"
   CASE "std"
      IF Len( a ) < 2
         RETURN NIL
      ENDIF
      nMean := nSum / Len( a )
      nSum := 0
      AEval( a, {| v | nSum += ( v - nMean ) ^ 2 } )
      nSum /= ( Len( a ) - 1 )
      RETURN iif( cAgg == "std", Sqrt( nSum ), nSum )
   ENDSWITCH
   _HF_Error( "unknown aggregate: " + cAgg )

   RETURN NIL

STATIC FUNCTION RAScan_( a )

   LOCAL i

   FOR i := Len( a ) TO 1 STEP -1
      IF a[ i ] != NIL
         RETURN i
      ENDIF
   NEXT

   RETURN 0

STATIC FUNCTION _HF_Decimals( n )

   LOCAL d

   FOR d := 0 TO 6
      IF Abs( Round( n, d ) - n ) < 0.0000001
         RETURN d
      ENDIF
   NEXT

   RETURN 6

STATIC FUNCTION _HF_FieldName( cName, aStru )

   LOCAL c := "", i, ch, n := 1, cBase

   cName := Upper( cName )
   FOR i := 1 TO Len( cName )
      ch := SubStr( cName, i, 1 )
      IF ( ch >= "A" .AND. ch <= "Z" ) .OR. ( ch >= "0" .AND. ch <= "9" ) .OR. ch == "_"
         c += ch
      ENDIF
   NEXT
   IF Empty( c ) .OR. IsDigit( c )
      c := "F" + c
   ENDIF
   c := Left( c, 10 )
   cBase := c
   DO WHILE AScan( aStru, {| s | s[ 1 ] == c } ) > 0
      n++
      c := Left( cBase, 10 - Len( hb_ntos( n ) ) ) + hb_ntos( n )
   ENDDO

   RETURN c

/* number with thousands and decimal separators */
STATIC FUNCTION _HF_Fmt( n, nDec, cDec, cThou )

   LOCAL c := LTrim( Str( Abs( n ), 30, nDec ) ), cInt, cFrac := "", nAt, cOut := ""

   IF ( nAt := At( ".", c ) ) > 0
      cInt := Left( c, nAt - 1 )
      cFrac := SubStr( c, nAt + 1 )
   ELSE
      cInt := c
   ENDIF
   IF ! Empty( cThou )
      DO WHILE Len( cInt ) > 3
         cOut := cThou + Right( cInt, 3 ) + cOut
         cInt := Left( cInt, Len( cInt ) - 3 )
      ENDDO
   ENDIF
   cOut := cInt + cOut
   IF ! Empty( cFrac )
      cOut += cDec + cFrac
   ENDIF
   IF n < 0 .AND. Round( n, nDec ) != 0
      cOut := "-" + cOut
   ENDIF

   RETURN cOut

STATIC FUNCTION _HF_Cell( x, nDec, cDec, cThou )

   IF HB_ISNUMERIC( x )
      RETURN _HF_Fmt( x, nDec, cDec, cThou )
   ELSEIF x == NIL
      RETURN ""
   ELSEIF HB_ISDATE( x )
      RETURN iif( cDec == ",", iif( Empty( x ), "", hb_DToC( x, "dd.mm.yyyy" ) ), _HF_Str( x ) )
   ENDIF

   RETURN _HF_Str( x )

STATIC FUNCTION _HF_Pad( c, nW, lRight )

   LOCAL n := hb_utf8Len( c )

   IF n > nW
      RETURN hb_utf8Left( c, nW - 1 ) + "~"
   ENDIF

   RETURN iif( lRight, Space( nW - n ) + c, c + Space( nW - n ) )

STATIC FUNCTION _HF_HTML( c )
   RETURN StrTran( StrTran( StrTran( c, "&", "&amp;" ), "<", "&lt;" ), ">", "&gt;" )

STATIC FUNCTION _HF_CSVField( c, cDelim )

   IF cDelim $ c .OR. '"' $ c .OR. Chr( 10 ) $ c .OR. Chr( 13 ) $ c
      RETURN '"' + StrTran( c, '"', '""' ) + '"'
   ENDIF

   RETURN c

STATIC FUNCTION _HF_CSVValue( x, cDelim, cDecPoint )

   LOCAL c

   IF HB_ISNUMERIC( x )
      c := LTrim( Str( x, 30, _HF_Decimals( x ) ) )
      RETURN iif( cDecPoint == ",", StrTran( c, ".", "," ), c )
   ENDIF

   RETURN _HF_CSVField( _HF_Str( x ), cDelim )

/* split a CSV line with quoted fields */
STATIC FUNCTION _HF_CSVSplit( cLine, cDelim )

   LOCAL a := {}, cField := "", lQuote := .F., i, ch, n := Len( cLine )

   FOR i := 1 TO n
      ch := SubStr( cLine, i, 1 )
      IF lQuote
         IF ch == '"'
            IF i < n .AND. SubStr( cLine, i + 1, 1 ) == '"'
               cField += '"'
               i++
            ELSE
               lQuote := .F.
            ENDIF
         ELSE
            cField += ch
         ENDIF
      ELSEIF ch == '"'
         lQuote := .T.
      ELSEIF ch == cDelim
         AAdd( a, cField )
         cField := ""
      ELSE
         cField += ch
      ENDIF
   NEXT
   AAdd( a, cField )

   RETURN a

/* CSV column: numbers, dates or text; "" -> NIL */
STATIC PROCEDURE _HF_TypeColumn( a, cDecPoint )

   LOCAL x, lNum := .T., lDate := .T., lAny := .F., i, v

   FOR EACH x IN a
      IF x == NIL .OR. Empty( x )
         LOOP
      ENDIF
      lAny := .T.
      IF lNum .AND. _HF_ParseNum( x, cDecPoint ) == NIL
         lNum := .F.
      ENDIF
      IF lDate .AND. _HF_ParseDate( x ) == NIL
         lDate := .F.
      ENDIF
      IF ! lNum .AND. ! lDate
         EXIT
      ENDIF
   NEXT
   FOR i := 1 TO Len( a )
      v := a[ i ]
      IF v == NIL .OR. Empty( v )
         a[ i ] := NIL
      ELSEIF lAny .AND. lNum
         a[ i ] := _HF_ParseNum( v, cDecPoint )
      ELSEIF lAny .AND. lDate
         a[ i ] := _HF_ParseDate( v )
      ENDIF
   NEXT

   RETURN

/* "-1234.5", "1.234,5" (cDecPoint ","), "1.5e3" -> number; NIL when not a number */
STATIC FUNCTION _HF_ParseNum( c, cDecPoint )

   LOCAL i, ch, lDig := .F., lPoint := .F., nE, cMant, nExp := 0

   c := AllTrim( c )
   IF cDecPoint == ","
      IF "," $ c
         c := StrTran( StrTran( c, ".", "" ), ",", "." )
      ELSEIF Occurs_( ".", c ) > 1 .OR. ( "." $ c .AND. Len( c ) - At( ".", c ) == 3 )
         c := StrTran( c, ".", "" )          /* 1.234 = thousand */
      ENDIF
   ENDIF
   nE := Max( At( "e", c ), At( "E", c ) )
   cMant := iif( nE > 0, Left( c, nE - 1 ), c )
   IF nE > 0
      IF _HF_ParseNum( SubStr( c, nE + 1 ), "." ) == NIL .OR. "." $ SubStr( c, nE + 1 )
         RETURN NIL
      ENDIF
      nExp := Val( SubStr( c, nE + 1 ) )
   ENDIF
   FOR i := 1 TO Len( cMant )
      ch := SubStr( cMant, i, 1 )
      DO CASE
      CASE ch >= "0" .AND. ch <= "9"
         lDig := .T.
      CASE ch == "." .AND. ! lPoint
         lPoint := .T.
      CASE ( ch == "-" .OR. ch == "+" ) .AND. i == 1
      OTHERWISE
         RETURN NIL
      ENDCASE
   NEXT
   IF ! lDig
      RETURN NIL
   ENDIF
   IF Left( cMant, 1 ) == "+"
      cMant := SubStr( cMant, 2 )
   ENDIF

   RETURN iif( nExp == 0, Val( cMant ), Val( cMant ) * ( 10 ^ nExp ) )

/* "2026-11-30", "30.11.2026", "30.11.2026." -> date; NIL otherwise */
STATIC FUNCTION _HF_ParseDate( c )

   LOCAL d := NIL, a

   c := AllTrim( c )
   IF Len( c ) == 10 .AND. SubStr( c, 5, 1 ) == "-" .AND. SubStr( c, 8, 1 ) == "-"
      d := hb_SToD( Left( c, 4 ) + SubStr( c, 6, 2 ) + SubStr( c, 9, 2 ) )
   ELSEIF "." $ c
      IF Right( c, 1 ) == "."
         c := Left( c, Len( c ) - 1 )
      ENDIF
      a := hb_ATokens( c, "." )
      IF Len( a ) == 3 .AND. Len( a[ 3 ] ) == 4 .AND. Len( a[ 1 ] ) <= 2 .AND. Len( a[ 2 ] ) <= 2 .AND. ;
         IsDigit( a[ 1 ] ) .AND. IsDigit( a[ 2 ] ) .AND. IsDigit( a[ 3 ] )
         d := hb_SToD( a[ 3 ] + StrZero( Val( a[ 2 ] ), 2 ) + StrZero( Val( a[ 1 ] ), 2 ) )
      ENDIF
   ENDIF

   RETURN iif( d == NIL .OR. Empty( d ), NIL, d )
