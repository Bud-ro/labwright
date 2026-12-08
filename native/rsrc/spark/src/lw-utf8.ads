with Lw.Rows;       use Lw.Rows;
with Lw.Encodings;  use Lw.Encodings;
with Lw.Code_Pages; use Lw.Code_Pages;

package Lw.Utf8 with
  Pure,
  Always_Terminates
is

   Max_Growth : constant := 3;

   type Outcome is (Read, Fell_Back, No_Room);

   function Has_High (Pool : Byte_Array; S : Span) return Boolean with
     Pre => Pool'First = 0 and then Fits (Pool'Length, Big (S.First), Big (S.Len));

   procedure Convert
     (Table    : Page_Words;
      E        : Encoding;
      Pool     : Byte_Array;
      Source   : Span;
      Into     : in out Byte_Array;
      Used     : in out Length;
      Result   : out Outcome)
   with
     Pre  => Whole (Table) and then Pool'First = 0 and then Into'First = 0 and then Used <= Into'Length
       and then Fits (Pool'Length, Big (Source.First), Big (Source.Len)),
     Post => Used <= Into'Length and then Used >= Used'Old;

end Lw.Utf8;
