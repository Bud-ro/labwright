with Lw.Geometry; use Lw.Geometry;

package Lw.Wire_Work with
  Pure,
  Always_Terminates
is

   type Fidelity is (No_Fidelity, Walked, Closed_Route, Stub);

   function Code (F : Fidelity) return U8 is (U8 (Fidelity'Pos (F)));

   type Known_Bit is (Type_Code_Known, Dimensions_Known, Ends_Disagree);

   function Bit (K : Known_Bit) return U8 is
     (case K is when Type_Code_Known => 1, when Dimensions_Known => 2, when Ends_Disagree => 4);

   type End_Bit is (Has_Anchor, Has_Meets, Behind);

   function Bit (K : End_Bit) return U32 is
     (case K is when Has_Anchor => 1, when Has_Meets => 2, when Behind => 4);

   type Placement is (No_Placement, Route_Placed, Face, Centre, Closing, Stub_Straight, Stub_Bent);

   function Code (P : Placement) return U32 is (U32 (Placement'Pos (P)));

   type Path_Kind is (No_Path, Points_Path, Tree_Path);

   type Path is record
      Kind           : Path_Kind;
      First          : U32;
      Count          : U32;
      Closing        : Maybe_Point;
      Slack          : Maybe_Point;
      On_Face        : End_Faces;
      Head_Walk      : Boolean;
      Patched        : Boolean;
      Source_Patched : Boolean;
   end record with
     Convention => C;

   function Blank_Path return Path is
     ((Kind => No_Path, First => 0, Count => 0, Closing => No_Point, Slack => No_Point, On_Face => [others => False],
       Head_Walk => False,
       Patched => False, Source_Patched => False));

   type Path_Array is array (Index range <>) of Path;

   type Path_Node is record
      P          : Point;
      Shape      : U16;
      Starts_Run : Boolean;
      Leaf_End   : U16;
   end record with
     Convention => C;

   type Path_Node_Array is array (Index range <>) of Path_Node;

   Max_Ends : constant := 512;

end Lw.Wire_Work;
