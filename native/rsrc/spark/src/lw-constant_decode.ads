with Lw.Rows;           use Lw.Rows;
with Lw.Types;          use Lw.Types;
with Lw.Table_Rows;     use Lw.Table_Rows;

package Lw.Constant_Decode with
  Pure,
  Always_Terminates
is

   Max_Depth : constant := 64;

   Element_Rows_Max : constant := 4096;

   subtype Depth_Level is Natural range 0 .. Max_Depth + 1;

   type Flat is record
      Scalar  : Boolean;
      Base    : Big;
      Len     : Length;
      Span_At : U32;
   end record;

   function Fits_Flat (Src : Byte_Array; F : Flat) return Boolean is (Src'First = 0
     and then Fits (Src'Length, F.Base, F.Len));

   type Made is record
      Elements : Length;
      Dims     : Length;
      Parts    : Length;
      Failed   : Boolean;
   end record;

   function Fits_Made
     (M : Made; Elements : Constant_Row_Array; Dims : Word_Array; Parts : Text_Array) return Boolean
   is (Elements'First = 0 and then Dims'First = 0 and then Parts'First = 0 and then M.Elements <= Elements'Length
       and then M.Dims <= Dims'Length and then M.Parts <= Parts'Length);

   function Blank (Object : U32; Of_Type : U32) return Constant_Row;

   function Sub (F : Flat; At_Pos : Big; Len : Big) return Span is
     (if F.Scalar then Empty else (First => F.Span_At + U32'Mod (At_Pos), Len => U32'Mod (Len)));

   procedure Path_Parts
     (Pool  : Byte_Array;
      Row   : in out Constant_Row;
      Parts : in out Text_Array;
      M     : in out Made)
   with
     Pre  => Pool'First = 0 and then Parts'First = 0 and then M.Parts <= Parts'Length,
     Post => M.Parts <= Parts'Length and then M.Elements = M.Elements'Old and then M.Dims = M.Dims'Old;

   procedure Typed
     (Types    : Type_Array;
      Words    : Word_Array;
      Pools    : Pool_Array;
      Src      : Byte_Array;
      Pool     : Byte_Array;
      F        : Flat;
      Of_Type : U32;
      Row      : in out Constant_Row;
      Elements : in out Constant_Row_Array;
      Dims     : in out Word_Array;
      Parts    : in out Text_Array;
      M        : in out Made;
      Ok       : out Boolean)
   with
     Pre  => Types'First = 0 and then Words'First = 0 and then Dims'First = 0 and then Parts'First = 0
       and then Src'First = 0 and then Pool'First = 0 and then Fits_Flat (Src, F)
       and then Fits_Made (M, Elements, Dims, Parts),
     Post => Fits_Made (M, Elements, Dims, Parts);

end Lw.Constant_Decode;
