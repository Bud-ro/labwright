with Lw.Rows;       use Lw.Rows;
with Lw.Types;      use Lw.Types;
with Lw.Table_Rows; use Lw.Table_Rows;

package Lw.Link_Paths with
  Pure,
  Always_Terminates
is

   type Link_Row_Array is array (Index range <>) of Link_Row;

   type Link_Part_Row_Array is array (Index range <>) of Link_Part_Row;

   type Path_Base is (Absolute, Relative, Not_A_Path, Unc, Other_Base);

   function Code (B : Path_Base) return U32 is (U32 (Path_Base'Pos (B)));

   type Link_Counts is record
      Paths : Length;
      Parts : Length;
   end record;

   procedure Bounds (Links : Link_Row_Array; Parts : Link_Part_Row_Array; Paths : out Length; Components : out Length)
   with
     Pre => Parts'First = 0;

   procedure Names (Links : Link_Row_Array; Parts : Link_Part_Row_Array; Out_Names : in out Dependency_Name_Row_Array)
   with
     Pre => Out_Names'First = 0 and then Out_Names'Length = Links'Length and then Links'First = 0
       and then Parts'First = 0;

   procedure Paths
     (Links     : Link_Row_Array;
      Parts     : Link_Part_Row_Array;
      Pool      : Byte_Array;
      Out_Paths : in out Link_Path_Row_Array;
      Texts     : in out Text_Array;
      Counts    : out Link_Counts)
   with
     Pre  => Texts'First = 0 and then Links'First = 0 and then Parts'First = 0 and then Out_Paths'First = 0
       and then Pool'First = 0,
     Post => Counts.Paths <= Out_Paths'Length and then Counts.Parts <= Texts'Length;

end Lw.Link_Paths;
