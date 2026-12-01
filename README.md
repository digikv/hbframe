# hbframe

Tables in memory for [Harbour](https://harbour.github.io/), like the pandas DataFrame of
Python: load a DBF, CSV file or array, then filter, sort, group, pivot, join and summarize
it in a line of code.

## Why

Harbour programs live on tables, yet every report repeats the same loops: total per customer,
per month, top ten, customers by quarter, invoices joined with customers. hbframe does those in
one call, the way pandas does in Python:

```harbour
o := HF_FromDBF( "racuni.dbf" ):Join( HF_FromDBF( "kupci.dbf" ), "KUPAC_ID" )

? o:GroupBy( "KUPAC", { { "IZNOS", "sum", "PROMET" }, { "IZNOS", "count", "RACUNA" } } ) ;
   :Sort( "PROMET", .T. ):Head( 10 ):ToString()

? o:Pivot( "KUPAC", "KVARTAL", "IZNOS", "sum", 0 ):ToString()
```

```
   kupac                   promet  računa     prosek
1  Đurđević d.o.o.   9.617.666,21     377  25.511,05
2  Mlekara Subotica  9.032.580,32     355  25.443,89
3  Žarko i sinovi    8.307.593,97     328  25.328,03
...                                          (tests/demo.prg, o:Serbian())
```

The results are tables again, so they can be saved as CSV, DBF or HTML, or drawn with
[hbplot](https://github.com/digikv/hbplot).

## Build and use

hbframe sorts with [hbnumpy](https://github.com/digikv/hbnumpy), so clone both side by side:

```
git clone https://github.com/digikv/hbnumpy
git clone https://github.com/digikv/hbframe
cd hbnumpy && hbmk2 hbnumpy.hbp && cd ..
cd hbframe && hbmk2 hbframe.hbp && cd ..
hbmk2 myprog.prg hbframe\hbframe.hbc          (hbnumpy.hbc is included by it)
```

Tested with Harbour 3.2 on Windows (MinGW, MSVC 64-bit) and Linux (gcc 32 / 64-bit).

## Creating a table

| Function | |
|---|---|
| `HFrame():New( aNames, aRows )` | names and rows: `{ { 1, "a" }, { 2, "b" } }` |
| `HF_FromArray( aRows [, aNames ] )` | without names the first row holds them |
| `HF_FromColumns( { "N" => aValues, ... } )` | from columns |
| `HF_FromHashes( aHashes )` | from an array of hashes (rows of JSON, SQL results) |
| `HF_FromDBF( cFile \| cAlias [, aFields [, bFor ] ] )` | a DBF file or an open work area; texts trimmed |
| `HF_FromCSV( cFile [, cDelim [, lHeader [, cDecPoint [, lText ] ] ] ] )` | delimiter found by itself; numbers, dates (2026-11-30, 30.11.2026) recognized |
| `HF_Concat( aTables )` | rows of several tables, columns by name |

A column is an array of values: numbers, texts, dates, logicals, and `NIL` for a missing
value. Column names are found without regard to case.

## Methods

| Method | Result |
|---|---|
| `Rows()`, `Cols()`, `Names()` | size, column names |
| `Col( xCol )`, `Get( nRow, xCol )`, `Row( nRow )` | a column (copy), a value, a row as a hash |
| `Set( nRow, xCol, x )`, `AddRow( aRow \| hRow )` | change a value, add a row |
| `AddCol( cName, aValues \| xValue \| bBlock )` | new column; `{| r | r[ "PRICE" ] * r[ "QTY" ] }` is evaluated per row |
| `Drop( xCols )`, `Rename( xCol, cNew )`, `Select( xCols )` | remove, rename, keep columns |
| `Head( n )`, `Tail( n )`, `Slice( nFrom, nTo )`, `Take( aRows )` | parts of the table |
| `Where( {| r | r[ "AMOUNT" ] > 1000 } )` | rows for which the block is true |
| `Sort( xCols [, xDesc ] )` | stable sort by one or more columns; `xDesc` `.T.` or `{ .F., .T. }`; `NIL` last |
| `GroupBy( xKeys, aAgg )` | one row per group; `aAgg`: `{ { cCol, cAgg [, cNewName ] }, ... }` |
| `Pivot( cRow, cCol, cValue [, cAgg [, xFill ] ] )` | rows x columns of distinct values, cells aggregated |
| `Join( oRight, xKeys [, cHow [, xRightKeys ] ] )` | `"inner"`, `"left"`, `"right"`, `"outer"`; same names on the right get `_R` |
| `Describe( [ xCols ] )` | count, mean, std, min, 25%, 50%, 75%, max of numeric columns |
| `ValueCounts( xCol )`, `Unique( xCol )` | how often each value appears; distinct values |
| `Sum`, `Mean`, `Min`, `Max`, `Count`, `Median`, `Std`, `Agg( xCol, cAgg )` | one value of a column |
| `CumSum( xCol )`, `Diff( xCol )`, `PctChange( xCol )`, `Rolling( xCol, n [, cAgg ] )` | arrays for `AddCol()`: running total, change, moving average |
| `DropNA( [ xCols ] )`, `FillNA( xCols, x )` | without missing values; fill them |
| `Eval( bBlock )`, `Clone()` | block per row; a copy |
| `ToString( [ nRows ] )` | the table as text (long tables: first and last rows) |
| `ToCSV()`, `SaveCSV( cFile )`, `ToHTML()`, `SaveDBF( cFile )` | output; the DBF structure is found from the values |
| `ToArray( [ lHeader ] )`, `ToHashes()` | rows as arrays or hashes |
| `ToSeries( xCat [, xValues ] )` | `{ aCategories, aSeries }` for `HPChart():New()` of hbplot |
| `Serbian()` | numbers shown and written as `1.234,56`, dates as `30.11.2026` |

Aggregates: `sum mean min max count` (values that are not `NIL`), `size` (rows), `first last
median std var nunique`. The column `"*"` with `size` counts the rows of a group.

Every method returns a new table, except `Set`, `AddRow`, `AddCol`, `Drop`, `Rename` and
`FillNA`, which change the table itself.

## Sort order of texts

By default texts sort by their bytes (the codepage), so in UTF-8 `Č Ć Đ Š Ž` come after `Z`.
`HF_Collation( "SR" )` sorts by the Serbian alphabet: `A B C Č Ć D Dž Đ E ... S Š T ... Z Ž`,
Latin and Cyrillic together, upper and lower case equal. `HF_Collation( NIL )` turns it off.

## Example with a chart

`tests/demo.prg` makes 2000 invoices, joins them with the customers, prints totals per
customer, customers by quarter, counts per city and statistics, and draws the monthly
turnover with a 3 month moving average with hbplot:

```harbour
g := o:GroupBy( "mesec", { "iznos", "sum", "promet" } )
g:AddCol( "prosek 3 m.", g:Rolling( "promet", 3 ) )
a := g:ToSeries( "mesec" )
HPChart():New( "Promet po mesecima", "bar", a[ 1 ], a[ 2 ] ):SavePNG( "promet.png" )
```

## Speed

100,000 rows (500 customers, 12 months), 32-bit MinGW on a modest machine: GroupBy 0.5 s,
Sort by 2 columns 0.7 s, Pivot 0.7 s, Where 0.35 s, CSV save 0.6 s and load 1.8 s.

## Tests

```
cd tests
hbmk2 test.prg && test                                 64 checks
hbmk2 demo.prg ../../hbplot/hbplot.hbc && demo         with hbplot next to hbframe
```

## License

The same license as Harbour: GPL 2 or later, with the Harbour exception, which allows linking
into programs under any license (see `LICENSE.txt`).

## Support

This library is developed in my spare time. If it helps you in your work, a voluntary donation to support further development is warmly appreciated:

- **PayPal:** `digikv@yahoo.com` ([donate](https://www.paypal.com/donate/?business=digikv%40yahoo.com&currency_code=EUR))
