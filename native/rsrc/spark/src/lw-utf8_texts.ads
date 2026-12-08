with Lw.Rows;       use Lw.Rows;
with Lw.Encodings;  use Lw.Encodings;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Code_Pages; use Lw.Code_Pages;

package Lw.Utf8_Texts with
  Pure,
  Always_Terminates
is

   type Span_Array is array (Index range <>) of Span;

   type Outcome is (Built, Invalid, No_Room, Too_Large);

   Bound_Cap : constant := 2 ** 40;

   procedure Gather
     (Spans : in out Span_Array;
      Count : Length;
      Pool  : Byte_Array;
      Keys  : in out U64_Array;
      Order : in out U32_Array;
      Kept  : out Length;
      Bound : out Big)
   with
     Pre  => Spans'First = 0 and then Pool'First = 0 and then Keys'First = 0 and then Order'First = 0
       and then Count <= Spans'Length and then Count <= Keys'Length and then Count <= Order'Length,
     Post => Kept <= Count and then Bound in 0 .. Bound_Cap;

   procedure Build
     (Table  : Page_Words;
      Spans  : Span_Array;
      Kept   : Length;
      Pool   : Byte_Array;
      E      : Encoding;
      Rows   : in out Utf8_Text_Row_Array;
      Extra  : in out Byte_Array;
      Used   : out Length;
      Result : out Outcome)
   with
     Pre  => Whole (Table) and then Spans'First = 0 and then Pool'First = 0 and then Rows'First = 0
       and then Extra'First = 0 and then Kept <= Spans'Length and then Kept <= Rows'Length,
     Post => Used <= Extra'Length;

end Lw.Utf8_Texts;
