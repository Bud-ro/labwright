with Lw.Rows;          use Lw.Rows;
with Lw.Types;         use Lw.Types;
with Lw.Table_Rows;    use Lw.Table_Rows;
with Lw.Link_Paths;    use Lw.Link_Paths;
with Lw.Summaries;     use Lw.Summaries;

package Lw.Node_Match with
  Pure,
  Always_Terminates
is

   type Match is record
      Link       : U32;
      Candidates : Length;
   end record;

   function Sub_Vi_Match
     (Pool       : Byte_Array;
      Name       : Span;
      Sections   : Section_Array;
      Link_Lists : Link_List_Row_Array;
      Links      : Link_Row_Array;
      Parts      : Link_Part_Row_Array;
      Texts      : Text_Array) return Match
   with
     Pre => Pool'First = 0 and then Texts'First = 0 and then Link_Lists'First = 0 and then Links'First = 0 and then Parts'First = 0;

   function Image_Row (Sections : Section_Array; Images : Image_Row_Array; Known : Boolean; Id : U32) return U32 with
     Pre => Sections'First = 0 and then Images'First = 0;

   function Type_Name (Pool : Byte_Array; Types : Type_Array; Start : U32) return Span with
     Pre => Pool'First = 0 and then Types'First = 0;

end Lw.Node_Match;
